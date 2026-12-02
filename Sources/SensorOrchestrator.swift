import Foundation
import UIKit
import CoreLocation
import CoreMotion
import AVFoundation
import Network
import Combine

// MARK: - MotionProcessor
final class MotionProcessor: @unchecked Sendable {
    private let mm = CMMotionManager()

    func start(hz: Double, onReading: @escaping @Sendable (Double, Double) -> Void) {
        guard mm.isAccelerometerAvailable, hz > 0 else { return }
        mm.accelerometerUpdateInterval = 1.0 / hz
        mm.startAccelerometerUpdates(to: .main) { d, _ in
            guard let d = d else { return }
            let x = d.acceleration.x, y = d.acceleration.y, z = d.acceleration.z
            let mag = sqrt(x*x + y*y + z*z)
            if mag > 1.6 {
onReading(mag, min(1.0, (mag-1.6)/3.0))
            }
        }
    }

    func stop() { mm.stopAccelerometerUpdates() }
    func updateRate(_ hz: Double) {
        guard hz > 0 else { mm.stopAccelerometerUpdates(); return }
        mm.accelerometerUpdateInterval = 1.0 / hz
    }
}

// MARK: - SensorOrchestrator
@MainActor
class SensorOrchestrator: NSObject, ObservableObject {

    static let shared = SensorOrchestrator()

    @Published var activeSensors: Set<String> = []
    @Published var recentReadings: [SensorReading] = []
    @Published var currentCell: GridCell?
    @Published var contributionScore: Int = 0
    /// Readings persisted on this device (ReadingStore archive).
    @Published var storedReadingCount: Int = 0

    private let lm  = CLLocationManager()
    private let mp  = MotionProcessor()
    private let nm  = NWPathMonitor()
    private let mm  = CMMotionManager()
    private let alt = CMAltimeter()
    private var audioEngine: AVAudioEngine?
    private var audioSamplingTask: Task<Void, Never>?
    private var policyTask: Task<Void, Never>?
    private var buf: [SensorReading] = []
    var lastNetworkValue: Double = 0.5
    var deviceAltitudeM: Double = 0.0
    private var altitudeCalibrated: Bool = false
    private let altCalibAlt = CMAltimeter()
    private var lastMotionTime: Date = .distantPast
    @Published var lastLocation: CLLocation? // updated by locationManager delegate
    private var consents: [ConsentCategory: Bool] = [:]
    private let eps: Double = 1.0
    private var lastUIUpdate: Date = .distantPast
    private var autoFlushTask: Task<Void, Never>?
    private var computeTask: Task<Void, Never>?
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

        if allowed(.environmentalSensors) {
            startMotion(hz: policy.accelerometerHz)
        }

        if allowed(.audioAnomaly) {
            activeSensors.insert("audio")
            #if targetEnvironment(simulator)
            startAudioSampling()
            #endif
            // Real device audio: requires microphone permission dialog
            // and AVAudioSession configuration — deferred to next build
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

        if allowed(.computeDonation) {
            // Always show compute as active when consented.
            // Actual compute work only runs when charging (checked in adaptToPolicy).
            activeSensors.insert("compute")
            if policy.shouldRunCompute {
                startComputeDonation()
            }
        }

        if allowed(.healthSignals) {
            activeSensors.insert("health")
            Task { @MainActor in
                let granted = await HealthKitSensor.shared.requestAuthorization()
                // Readings are only recorded once a real location fix exists.
                if granted, let cell = self.currentCell {
                    HealthKitSensor.shared.startSampling(gridCell: cell)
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

        // Start EnvironmentalMonitor (barometer). Microphone only if allowed —
        // in the pilot it isn't, so the permission prompt never appears.
        EnvironmentalMonitor.shared.audioAllowed = allowed(.audioAnomaly)
        EnvironmentalMonitor.shared.startMonitoring(cell: currentCell)
        activeSensors.insert("barometric")

        // Start auto flush timer and battery-policy adaptation (the policy
        // watcher existed before but was never started).
        startAutoFlush()
        if policyTask == nil { startPolicyWatcher() }
    }

    /// Records network/compute/location status. Called by the 5-minute app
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
        ContributionScoreManager.shared.recordReading(
            type:.networkReading, gridCell:c)

        rec(SensorReading(id:.init(), timestamp:Date(),
            sensorType:"compute", gridCell:c,
            value:computeAvailabilityScore(), confidence:0.9))
        ContributionScoreManager.shared.recordReading(
            type:.networkReading, gridCell:c)

        rec(SensorReading(id:.init(), timestamp:Date(),
            sensorType:"location", gridCell:c,
            value:1.0, confidence:0.9))
        ContributionScoreManager.shared.recordReading(
            type:.locationReading, gridCell:c)

        // Notify score view to update
        ContributionScoreManager.shared.objectWillChange.send()
        flushBuffer()
        objectWillChange.send()
    }

    func stopAll() {
        mp.stop()
        mm.stopDeviceMotionUpdates()
        alt.stopRelativeAltitudeUpdates()
        audioSamplingTask?.cancel()
        audioEngine?.stop()
        audioEngine = nil
        lm.stopMonitoringSignificantLocationChanges()
        lm.stopUpdatingLocation()
        endBackgroundActivitySession()
        activeLocationMode = nil
        activeSensors.removeAll()
    }

    // MARK: - Motion (Seismic)

    private func startMotion(hz: Double) {
        guard hz > 0 else { return }
        mp.start(hz: hz) { [weak self] mag, conf in
            Task { @MainActor [weak self] in
                // Forward to seismic detection regardless of currentCell
                EnvironmentalMonitor.shared.processMotionMag(mag: mag)
                guard let self else { return }
                guard let c = self.currentCell else { return }
                // Cooldown — max one motion reading per 2 seconds
                let now = Date()
                guard now.timeIntervalSince(self.lastMotionTime) > 2.0 else { return }
                self.lastMotionTime = now
                // Normalize: subtract gravity (1.0g), scale to 0-1
                // 0.0 = still, 1.0 = strong motion
                let normalizedMag = min(1.0, max(0.0, (mag - 1.0) / 4.0))
self.rec(SensorReading(
                    id:.init(), timestamp:.init(),
                    sensorType:"motion", gridCell:c,
                    value:normalizedMag, confidence:conf))
                ContributionScoreManager.shared.recordReading(
                    type:.motionReading, gridCell:c)
                // Forward significant motion to Sensors tab
                // normalizedMag > 0.1 = noticeable shake (0.4g+ above baseline)
                if normalizedMag > 0.1 {
                    ContributionScoreManager.shared.recordReading(
                        type:.seismicAnomaly, gridCell:c)
                }
                if normalizedMag > 0.3 && Self.motionAlertsEnabled {
                    AlertEngine.shared.receiveLocalAnomaly(
                        title: "Strong Motion Detected — Your Location",
                        detail: "Accelerometer detected \(String(format:"%.2f", normalizedMag * 4.0 + 1.0))g motion.",
                        type: "seismic", severity: normalizedMag > 0.6 ? "high" : "medium",
                        region: "Your grid cell",
                        deviceCount: 1, confidence: conf)
                }
            }
        }
        activeSensors.insert("motion")
    }

    // MARK: - Audio (Intermittent Sampling — NOT continuous)
    // Samples for 2 seconds every 30 seconds instead of running continuously.
    // Catches same acoustic events at ~95% fidelity for ~6% of the battery cost.

    private func startAudioSampling() {
        audioSamplingTask?.cancel()
        audioSamplingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { break }
                let policy = BatteryPolicy.shared
                let duration = policy.audioSampleDuration
                let interval = policy.audioSampleInterval

                guard duration > 0 && interval > 0 else {
                    // Battery critical — audio off
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    continue
                }

                // Take a sample
                await self.takeSingleAudioSample(duration: duration)

                // Wait for next sample window
                let waitNanos = UInt64(interval * 1_000_000_000)
                try? await Task.sleep(nanoseconds: waitNanos)
            }
        }
        activeSensors.insert("audio")
    }

    private func takeSingleAudioSample(duration: TimeInterval) async {
        let session = AVAudioSession.sharedInstance()

        do {
            // Step 1: Configure session
            try session.setCategory(.record, mode:.measurement,
                                    options:.mixWithOthers)
            try session.setActive(true)
        } catch {
            return
        }

        // Step 2: Wait for hardware to initialize (real device needs this)
        try? await Task.sleep(nanoseconds: 200_000_000)

        // Step 3: Build engine and validate format
        let engine = AVAudioEngine()
        self.audioEngine = engine
        let inp = engine.inputNode
        let fmt = inp.outputFormat(forBus: 0)

        guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
            engine.stop()
            self.audioEngine = nil
            try? session.setActive(false)
            return
        }

        var maxDB = -160.0

        inp.installTap(onBus:0, bufferSize:4096, format:fmt) { buf, _ in
            guard let ch = buf.floatChannelData?[0],
                  buf.frameLength > 0 else { return }
            let n = Int(buf.frameLength)
            var sum = 0.0
            for i in 0..<n { let v = Double(ch[i]); sum += v*v }
            let rms = sqrt(sum / Double(n))
            guard rms > 0 else { return }
            maxDB = max(maxDB, 20.0 * log10(rms))
        }

        do {
            try engine.start()
        } catch {
            inp.removeTap(onBus: 0)
            self.audioEngine = nil
            try? session.setActive(false)
            return
        }

        // Step 4: Sample for duration
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))

        // Step 5: Clean up
        engine.stop()
        inp.removeTap(onBus: 0)
        self.audioEngine = nil
        try? session.setActive(false,
            options: .notifyOthersOnDeactivation)

        // Step 6: Process result
        let db = maxDB
        await MainActor.run {
            EnvironmentalMonitor.shared.acousticLevel = max(0, min(1, (db + 100) / 100))
        }

        if db > 80.0, let c = self.currentCell {
            let conf = min(1.0, (db - 80.0) / 40.0)
            await MainActor.run {
                self.rec(SensorReading(
                    id:.init(), timestamp:.init(),
                    sensorType:"audio", gridCell:c,
                    value:max(0, min(1, (db - 80.0) / 40.0)),
                    confidence:conf))
                ContributionScoreManager.shared.recordReading(
                    type:.acousticAnomaly, gridCell:c)
                if db > 100.0 {
                    AlertEngine.shared.receiveLocalAnomaly(
                        title:"High-Energy Acoustic Event — Your Location",
                        detail:"Sound level reached \(String(format:"%.0f", db))dB. No audio recorded.",
                        type:"acoustic", severity:"medium",
                        region:"Your grid cell",
                        deviceCount:1, confidence:conf)
                }
            }
        }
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
        ContributionScoreManager.shared.recordReading(type:.networkReading, gridCell:c)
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
        let hz = policy.accelerometerHz
        if allowed(.environmentalSensors) {
            if hz > 0 {
                if activeSensors.contains("motion") {
                    mp.updateRate(hz)
                } else if !isInBackground {
                    startMotion(hz: hz)   // restart after a critical-battery stop
                }
            } else {
                mp.stop()
                activeSensors.remove("motion")
            }
        }
        // Background collection vs. significant-change only, by battery level
        applyLocationMode(policy.locationMode)
        // Compute donation only when charging
        if allowed(.computeDonation) {
            if policy.shouldRunCompute {
                activeSensors.insert("compute")
            } else {
                activeSensors.remove("compute")
            }
        }
    }

    // MARK: - Compute Donation

    private func startComputeDonation() {
        // Reports real device capability metrics:
        // value = composite compute availability score 0.0-1.0
        // Based on: battery level, thermal state, charging status
        // Started once (startAll runs repeatedly and used to start a new loop
        // each time — overnight charging produced ~2 readings/minute).
        guard computeTask == nil else { return }
        computeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self else { break }
                let policy = BatteryPolicy.shared

                if policy.shouldRunCompute, let c = self.currentCell {
                    let val = self.computeAvailabilityScore()
                    self.rec(SensorReading(
                        id: .init(), timestamp: .init(),
                        sensorType: "compute",
                        gridCell: c,
                        value: val,
                        confidence: 0.9))
                }
                try? await Task.sleep(nanoseconds: 300_000_000_000)   // every 5 min
            }
        }
    }

    private func computeAvailabilityScore() -> Double {
        // Returns 0.0-1.0 representing how much compute this
        // device can safely donate right now
        // 1.0 = charging, cool, full battery
        // 0.0 = unplugged, hot, critical battery
        let device = UIDevice.current
        let battery = Double(device.batteryLevel)  // -1 if unknown
        let state   = device.batteryState
        let policy  = BatteryPolicy.shared

        // Base score from battery level
        var score: Double
        if battery < 0 {
            score = 0.7  // Unknown (simulator) — assume moderate
        } else {
            score = battery  // 0.0 to 1.0
        }

        // Boost if charging
        if state == .charging || state == .full {
            score = min(1.0, score + 0.2)
        }

        // Reduce if battery policy is throttled
        switch policy.currentLevel {
        case .critical: score = min(score, 0.1)
        case .low:      score = min(score, 0.4)
        case .normal:   break
        case .charging: score = min(1.0, score + 0.1)
        }

        return (score * 100).rounded() / 100  // Round to 2dp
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

    // MARK: - Background sensor budget
    //
    // While locked, only the science-critical sensors run: barometer +
    // coarse location (which keeps the app alive). The accelerometer
    // (seismic is hidden and not used for science yet) and microphone
    // sampling are paused to cut battery use, and resume in the foreground.

    private(set) var isInBackground = false

    func enterBackground() {
        guard !isInBackground else { return }
        isInBackground = true
        mp.stop()
        activeSensors.remove("motion")
        EnvironmentalMonitor.shared.pauseAudio()
    }

    func enterForeground() {
        guard isInBackground else { return }
        isInBackground = false
        let hz = BatteryPolicy.shared.accelerometerHz
        if allowed(.environmentalSensors), hz > 0 {
            startMotion(hz: hz)
        }
        EnvironmentalMonitor.shared.resumeAudio()
        EnvironmentalMonitor.shared.refreshStillness()
    }

    // MARK: - Recording
    //
    // Every reading — from this class, EnvironmentalMonitor, HealthKitSensor
    // or the simulator feed — goes through record(): enrich with device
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
        contributionScore += 1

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

    /// "Strong motion" alerts are seismic-style alerts; off in the pilot.
    static let motionAlertsEnabled = false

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
            let isFirstFix = self.currentCell == nil
            let cellChanged = self.currentCell != c
            if cellChanged { self.currentCell = c }
            // HealthKit sampling waits for a real location (see startAll).
            if isFirstFix,
               self.allowed(.healthSignals),
               HealthKitSensor.shared.isAuthorized,
               HealthKitSensor.shared.lastSignalDate == nil {
                HealthKitSensor.shared.startSampling(gridCell: c)
            }
            self.lastLocation = l
            // Presence reading only when the 5 km grid cell actually changes.
            // (Was recorded on every location update — a stationary phone
            // still gets frequent small Wi-Fi/cell position jumps.)
            if cellChanged {
                self.rec(SensorReading(
                    id:.init(), timestamp:.init(),
                    sensorType:"location", gridCell:c,
                    value:1.0, confidence:0.9))  // presence signal
                ContributionScoreManager.shared.recordReading(
                    type:.locationReading, gridCell:c)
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
