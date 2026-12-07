import Foundation
import UIKit
import CoreLocation
import CoreMotion
import Network
import Combine

// MARK: - SensorOrchestrator
@MainActor
class SensorOrchestrator: NSObject, ObservableObject {

    static let shared = SensorOrchestrator()

    @Published var activeSensors: Set<String> = []
    @Published var recentReadings: [SensorReading] = []
    @Published var currentCell: GridCell?
    /// Readings persisted on this device (ReadingStore archive).
    @Published var storedReadingCount: Int = 0

    private let lm  = CLLocationManager()
    private let nm  = NWPathMonitor()
    private var policyTask: Task<Void, Never>?
    private var buf: [SensorReading] = []
    var lastNetworkValue: Double = 0.5
    var deviceAltitudeM: Double = 0.0
    private var altitudeCalibrated: Bool = false
    @Published var lastLocation: CLLocation? // updated by locationManager delegate
    private var consents: [ConsentCategory: Bool] = [:]
    private let eps: Double = 1.0
    private var lastUIUpdate: Date = .distantPast
    private var autoFlushTask: Task<Void, Never>?
    /// Location mode currently applied (nil = not started / calibrating).
    private var activeLocationMode: BatteryPolicy.LocationMode?
    /// CLBackgroundActivitySession (iOS 17+), held while collecting in the
    /// background. Typed as AnyObject because the deployment target is iOS 16.
    private var backgroundActivitySession: AnyObject?
    private var lastLocationHeartbeat: Date = .distantPast
    private let localTimestampFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone.current
        return f
    }()

    /// Consented AND offered in the pilot.
    func allowed(_ c: ConsentCategory) -> Bool {
        consents[c] == true && c.isOfferedInPilot
    }

    // MARK: - Start / Stop

    func startAll(consents: [ConsentCategory: Bool]) {
        self.consents = consents
        let policy = BatteryPolicy.shared

        // Load cached altitude first: it decides whether location starts in
        // calibration mode (precise, one-off) or collection mode.
        // (Previously this ran after location setup, so a cached altitude
        // never took effect and precise updates were never stopped.)
        calibrateAltitude()

        if allowed(.locationAggregated)
           && !activeSensors.contains("location") {
            lm.delegate = self
            lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
            lm.allowsBackgroundLocationUpdates = true
            lm.pausesLocationUpdatesAutomatically = false
            lm.requestWhenInUseAuthorization()
            if !altitudeCalibrated {
                // One-off precise fix to calibrate altitude; the delegate
                // switches to the battery-appropriate mode afterwards.
                lm.distanceFilter = 1
                lm.startUpdatingLocation()
            } else {
                applyLocationMode(policy.locationMode)
            }
            activeSensors.insert("location")
        }

        if allowed(.networkMesh) {
            activeSensors.insert("network")
            let netQueue = DispatchQueue(label: "worldpulse.network")
            nm.pathUpdateHandler = { [weak self] path in
                Task { @MainActor [weak self] in
                    self?.handleNet(path)
                }
            }
            nm.start(queue: netQueue)
            // Fire immediately with current path state
            netQueue.async { [weak self] in
                guard let self = self else { return }
                let path = self.nm.currentPath
                Task { @MainActor [weak self] in
                    self?.handleNet(path)
                }
            }
        }

        // Record an initial heartbeat only if we already have a real location.
        // Readings are never attributed to a placeholder grid cell.
        if currentCell != nil { heartbeat() }
        Task { [weak self] in
            let n = await ReadingStore.shared.totalCount()
            self?.storedReadingCount = n
        }

        // Start EnvironmentalMonitor (barometer + motion activity).
        EnvironmentalMonitor.shared.startMonitoring(cell: currentCell)
        activeSensors.insert("barometric")

        // Start auto flush timer and battery-policy adaptation (the policy
        // watcher existed before but was never started).
        startAutoFlush()
        if policyTask == nil { startPolicyWatcher() }
    }

    /// Records network/location status. Called by the 5-minute app
    /// timer, location updates and background refresh; rate-limited so
    /// those sources together produce at most one heartbeat per ~5 minutes.
    func heartbeat() {
        // No real location yet → nothing to attribute readings to.
        guard let c = currentCell else { return }
        let now = Date()
        guard now.timeIntervalSince(lastLocationHeartbeat) >= 290 else { return }
        lastLocationHeartbeat = now
        // Use last known network value from handleNet
        // NWPathMonitor.currentPath is unreliable outside the update handler
        let netVal = lastNetworkValue
        rec(SensorReading(id:.init(), timestamp:Date(),
            sensorType:"network", gridCell:c,
            value:netVal, confidence:0.95))
        rec(SensorReading(id:.init(), timestamp:Date(),
            sensorType:"location", gridCell:c,
            value:1.0, confidence:0.9))
        flushBuffer()
        objectWillChange.send()
    }

    func stopAll() {
        EnvironmentalMonitor.shared.stop()
        lm.stopMonitoringSignificantLocationChanges()
        lm.stopUpdatingLocation()
        endBackgroundActivitySession()
        activeLocationMode = nil
        activeSensors.removeAll()
    }

    // MARK: - Network

    private func handleNet(_ p: NWPath) {
        guard activeSensors.contains("network") else { return }
        let val = Self.networkQuality(p)
        let changed = val != lastNetworkValue
        lastNetworkValue = val  // cache for heartbeat
        // Record only real changes (Wi-Fi ↔ cellular etc.), not every
        // path callback with the same quality.
        guard changed, let c = currentCell else { return }
        rec(SensorReading(id:.init(), timestamp:.init(),
            sensorType:"network", gridCell:c, value:val, confidence:0.95))
    }

    private static func networkQuality(_ p: NWPath) -> Double {
        // Encode richer network quality signal:
        // 1.0 = WiFi connected (highest quality)
        // 0.8 = Cellular 5G
        // 0.6 = Cellular LTE
        // 0.4 = Cellular 3G or lower
        // 0.2 = Expensive/constrained path
        // 0.0 = No connection
        let val: Double
        if p.status != .satisfied {
            val = 0.0
        } else if p.usesInterfaceType(.wifi) {
            val = 1.0
        } else if p.usesInterfaceType(.cellular) {
            if p.isConstrained {
                val = 0.4
            } else if p.isExpensive {
                val = 0.6
            } else {
                val = 0.8
            }
        } else if p.usesInterfaceType(.wiredEthernet) {
            val = 1.0
        } else {
            val = 0.5
        }

        return val
    }

    // MARK: - Policy Watcher
    // Adapts sensor rates automatically when battery level changes

    private func startPolicyWatcher() {
        policyTask?.cancel()
        policyTask = Task { [weak self] in
            var lastLevel = BatteryPolicy.BatteryLevel.normal
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000) // check every 30s
                guard let self = self else { break }
                let policy = BatteryPolicy.shared
                let newLevel = policy.currentLevel
                if newLevel != lastLevel {
                    lastLevel = newLevel
                    self.adaptToPolicy(policy)
                }
            }
        }
    }

    private func adaptToPolicy(_ policy: BatteryPolicy) {
        // Background collection vs. significant-change only, by battery level
        applyLocationMode(policy.locationMode)
    }

    // MARK: - Background collection
    //
    // iOS suspends the app shortly after the screen locks, which stops the
    // barometer (CMAltimeter has no history API, so missed pressure is lost).
    // Keeping coarse standard location updates running — with the "location"
    // background mode and allowsBackgroundLocationUpdates — keeps the app
    // alive so pressure keeps being sampled. Coarse (1 km) accuracy uses
    // Wi-Fi/cell positioning, not continuous GPS. When the battery is low the
    // app falls back to significant-change monitoring (wakes only on ~500 m
    // moves), accepting gaps to protect the battery.

    private func applyLocationMode(_ mode: BatteryPolicy.LocationMode) {
        guard allowed(.locationAggregated), altitudeCalibrated else { return }
        guard mode != activeLocationMode else { return }
        activeLocationMode = mode

        switch mode {
        case .continuous:
            lm.stopMonitoringSignificantLocationChanges()
            lm.desiredAccuracy = kCLLocationAccuracyKilometer
            lm.distanceFilter = 1000   // fewer wake-ups; grid cells are 5 km
            lm.pausesLocationUpdatesAutomatically = false
            lm.allowsBackgroundLocationUpdates = true
            lm.showsBackgroundLocationIndicator = true
            lm.startUpdatingLocation()
            beginBackgroundActivitySession()
        case .significantOnly:
            lm.stopUpdatingLocation()
            lm.startMonitoringSignificantLocationChanges()
            endBackgroundActivitySession()
        }
    }

    /// iOS 17+: keeps "When In Use" authorization effective while the app
    /// runs in the background. Must be created while the app is in use.
    private func beginBackgroundActivitySession() {
        guard backgroundActivitySession == nil else { return }
        if #available(iOS 17.0, *) {
            backgroundActivitySession = CLBackgroundActivitySession()
        }
    }

    private func endBackgroundActivitySession() {
        if #available(iOS 17.0, *) {
            (backgroundActivitySession as? CLBackgroundActivitySession)?.invalidate()
        }
        backgroundActivitySession = nil
    }

    // MARK: - Foreground / background

    private(set) var isInBackground = false

    func enterBackground() {
        isInBackground = true
    }

    func enterForeground() {
        guard isInBackground else { return }
        isInBackground = false
        EnvironmentalMonitor.shared.refreshStillness()
    }

    // MARK: - Recording
    //
    // Every reading — from this class, EnvironmentalMonitor or the tendency
    // engine — goes through record(): enrich with device
    // metadata, show in the UI, buffer, and persist via UploadService
    // (which writes to ReadingStore before attempting any network upload).

    /// Entry point for readings produced outside this class.
    func injectReading(_ reading: SensorReading) {
        record(reading, locationMethod: nil)
    }

    private func rec(_ reading: SensorReading) {
        record(reading, locationMethod: "significant")
    }

    private func record(_ reading: SensorReading, locationMethod: String?) {
        var r = reading
        r.deviceIdToken       = worldPulseDeviceToken(for: r.timestamp)   // rotates daily
        r.deviceModel         = Self.hardwareModel
        r.motionState         = EnvironmentalMonitor.shared.motionState
        r.thermalState        = Self.thermalStateName(ProcessInfo.processInfo.thermalState)
        r.altitudeM           = deviceAltitudeM
        // Pressure correction: +1 hPa per 8m altitude
        r.altitudeOffsetHPa   = deviceAltitudeM / 8.0

        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        let rawBattery = Double(device.batteryLevel)
        r.batteryLevel        = rawBattery >= 0 ? rawBattery : -1.0   // -1 = unknown
        r.isCharging          = device.batteryState == .charging
                                || device.batteryState == .full
        r.iosVersion          = device.systemVersion
        r.appVersion          = Self.appVersionString
        r.privacyEpsilon      = eps
        r.anonymizationVersion = "v2-daily-token"
        r.gridResolutionKm    = 5.0
        if let method = locationMethod { r.locationMethod = method }
        if let acc = lastLocation?.horizontalAccuracy, acc >= 0 {
            r.locationAccuracyM = acc
        }

        // Local timestamp for NOAA correlation
        r.localTimestamp = localTimestampFormatter.string(from: r.timestamp)
        let offsetSeconds = TimeZone.current.secondsFromGMT(for: r.timestamp)
        r.utcOffset = String(format: "%+03d:%02d",
                             offsetSeconds / 3600, abs(offsetSeconds % 3600) / 60)

        recentReadings.insert(r, at: 0)
        if recentReadings.count > 50 { recentReadings.removeLast() }
        lastUIUpdate = Date()

        buf.append(r)
        if buf.count >= 5 { flushBuffer() }
    }

    /// Recorded with every reading so thermal drift can be studied.
    static func thermalStateName(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal:  return "nominal"
        case .fair:     return "fair"
        case .serious:  return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    /// Hardware identifier such as "iPhone15,3" (needed to report data quality
    /// by phone model). Simulator reports its host machine identifier.
    static let hardwareModel: String = {
        var info = utsname()
        uname(&info)
        let bytes = Mirror(reflecting: info.machine).children.compactMap { $0.value as? Int8 }
        let chars = bytes.prefix { $0 != 0 }.map { Character(UnicodeScalar(UInt8(bitPattern: $0))) }
        return String(chars)
    }()

    /// "1.1.0 (5)" — marketing version plus build, so data from different
    /// builds can be told apart.
    static let appVersionString: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }()

    /// Hands buffered readings to UploadService, which persists them first.
    private func flushBuffer() {
        guard !buf.isEmpty else { return }
        let b = buf
        buf = []
        Task { await UploadService.shared.upload(b) }
    }

    /// Persist buffered readings now and wait until they are on disk.
    /// Called on backgrounding, by background tasks and before export.
    func forceFlush() async {
        guard !buf.isEmpty else { return }
        let b = buf
        buf = []
        await UploadService.shared.upload(b)
    }

    // Auto-flush every 30 seconds so the buffer never holds readings for long.
    // Started once, even though startAll() runs on every consent change.
    private func startAutoFlush() {
        guard autoFlushTask == nil else { return }
        autoFlushTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self else { break }
                await self.forceFlush()
            }
        }
    }

    private func calibrateAltitude() {
        let cached = UserDefaults.standard.double(forKey: "wp_altitude_m")
        let calibDate = UserDefaults.standard.object(forKey: "wp_altitude_date") as? Date
        if abs(cached) > 1.0, let date = calibDate,
           Date().timeIntervalSince(date) < 7 * 24 * 3600 {
            deviceAltitudeM = cached
            altitudeCalibrated = true
            return
        }
        // Altitude will be set when GPS location arrives in delegate
    }
}

// MARK: - CLLocationManagerDelegate
extension SensorOrchestrator: CLLocationManagerDelegate {
    nonisolated func locationManager(
        _ m: CLLocationManager,
        didUpdateLocations ls: [CLLocation]
    ) {
        guard let l = ls.last else { return }
        let coord = l.coordinate
        let gpsAltitude = l.altitude
        let vertAccuracy = l.verticalAccuracy
                Task { @MainActor [weak self] in
            guard let self else { return }
            let c = GridCell(coord)
            let cellChanged = self.currentCell != c
            if cellChanged { self.currentCell = c }
            self.lastLocation = l
            // Presence reading only when the 5 km grid cell actually changes.
            // (Was recorded on every location update — a stationary phone
            // still gets frequent small Wi-Fi/cell position jumps.)
            if cellChanged {
                self.rec(SensorReading(
                    id:.init(), timestamp:.init(),
                    sensorType:"location", gridCell:c,
                    value:1.0, confidence:0.9))  // presence signal
                EnvironmentalMonitor.shared.updateCell(c)
            }
            // heartbeat() is rate-limited internally (every 5 min at most).
            self.heartbeat()
            // Calibrate altitude from GPS — most accurate source
            if !self.altitudeCalibrated && vertAccuracy > 0 {
                self.deviceAltitudeM = gpsAltitude
                self.altitudeCalibrated = true
                UserDefaults.standard.set(gpsAltitude, forKey: "wp_altitude_m")
                UserDefaults.standard.set(Date(), forKey: "wp_altitude_date")
                // Calibration done: switch to the battery-appropriate mode.
                self.applyLocationMode(BatteryPolicy.shared.locationMode)
            }
        }
    }

    nonisolated func locationManager(
        _ m: CLLocationManager,
        didFailWithError error: Error
    ) {
        // Location unavailable — not critical, grid cell stays as last known
    }
}
