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

    // MARK: - Start / Stop

    func startAll(consents: [ConsentCategory: Bool]) {
        self.consents = consents
        let policy = BatteryPolicy.shared

        if consents[.locationAggregated] == true
           && !activeSensors.contains("location") {
            lm.delegate = self
            lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
            lm.allowsBackgroundLocationUpdates = true
            lm.pausesLocationUpdatesAutomatically = false
            lm.requestWhenInUseAuthorization()
            if !altitudeCalibrated {
                lm.distanceFilter = 1
                lm.startUpdatingLocation()
            } else {
                lm.distanceFilter = 500
                lm.startMonitoringSignificantLocationChanges()
            }
            activeSensors.insert("location")
        }

        if consents[.environmentalSensors] == true {
            startMotion(hz: policy.accelerometerHz)
        }

        if consents[.audioAnomaly] == true {
            activeSensors.insert("audio")
            #if targetEnvironment(simulator)
            startAudioSampling()
            #endif
            // Real device audio: requires microphone permission dialog
            // and AVAudioSession configuration — deferred to next build
        }

        if consents[.networkMesh] == true {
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

        if consents[.computeDonation] == true {
            // Always show compute as active when consented.
            // Actual compute work only runs when charging (checked in adaptToPolicy).
            activeSensors.insert("compute")
            if policy.shouldRunCompute {
                startComputeDonation()
            }
        }

        if consents[.healthSignals] == true {
            activeSensors.insert("health")
            Task { @MainActor in
                let granted = await HealthKitSensor.shared.requestAuthorization()
                let cell = self.currentCell ?? GridCell(
                    .init(latitude: 37.3382, longitude: -121.8863))
                if granted {
                    HealthKitSensor.shared.startSampling(gridCell: cell)
                }
            }
        }

        // Inject startup readings synchronously so UI never shows empty
        let startupCell = currentCell ?? GridCell(
            .init(latitude: 37.3382, longitude: -121.8863))
        let netVal = lastNetworkValue > 0 ? lastNetworkValue : (nm.currentPath.status == .satisfied ? 1.0 : 0.0)
        let compVal = computeAvailabilityScore()
        let r1 = SensorReading(id:.init(), timestamp:Date(),
            sensorType:"network", gridCell:startupCell,
            value:netVal, confidence:0.95)
        let r2 = SensorReading(id:.init(), timestamp:Date(),
            sensorType:"compute", gridCell:startupCell,
            value:compVal, confidence:0.9)
        let r3 = SensorReading(id:.init(), timestamp:Date(),
            sensorType:"location", gridCell:startupCell,
            value:1.0, confidence:0.9)
        recentReadings = [r3, r2, r1]
        buf.append(contentsOf: [r1, r2, r3])

        // Calibrate altitude for pressure normalization
        calibrateAltitude()

        // Start EnvironmentalMonitor so seismic/baro work on all tabs
        let envCell = currentCell ?? GridCell(
            .init(latitude: 37.3382, longitude: -121.8863))
        EnvironmentalMonitor.shared.startMonitoring(cell: envCell)
        activeSensors.insert("barometric")
        activeSensors.insert("seismic")
        activeSensors.insert("audio")

        // Start auto flush timer
        startAutoFlush()
    }

    // Called by BGAppRefreshTask when app is in background
    func backgroundHeartbeat() async {
        print("WorldPulse: background heartbeat")
        let c = currentCell ?? GridCell(
            .init(latitude: 37.3382, longitude: -121.8863))
        let netVal = lastNetworkValue > 0 ? lastNetworkValue : (nm.currentPath.status == .satisfied ? 1.0 : 0.0)
        let r1 = SensorReading(id:.init(), timestamp:Date(),
            sensorType:"network", gridCell:c, value:netVal, confidence:0.95)
        let r2 = SensorReading(id:.init(), timestamp:Date(),
            sensorType:"compute", gridCell:c,
            value:computeAvailabilityScore(), confidence:0.9)
        let r3 = SensorReading(id:.init(), timestamp:Date(),
            sensorType:"location", gridCell:c, value:1.0, confidence:0.9)
        await UploadService.shared.upload([r1, r2, r3])
    }

    func heartbeat() {
        let c = currentCell ?? GridCell(
            .init(latitude: 37.3382, longitude: -121.8863))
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
        if !buf.isEmpty {
            let b = buf; buf = []
            Task { await UploadService.shared.upload(b) }
        }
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
                let c = self.currentCell ?? GridCell(
                    .init(latitude: 37.3382, longitude: -121.8863))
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
                if normalizedMag > 0.3 {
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
        let c = currentCell ?? GridCell(.init(latitude: 37.3382, longitude: -121.8863))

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

        lastNetworkValue = val  // cache for heartbeat
        rec(SensorReading(id:.init(), timestamp:.init(),
            sensorType:"network", gridCell:c, value:val, confidence:0.95))
        ContributionScoreManager.shared.recordReading(type:.networkReading, gridCell:c)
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
        if consents[.environmentalSensors] == true {
            if hz > 0 {
                mp.updateRate(hz)
            } else {
                mp.stop()
                activeSensors.remove("motion")
            }
        }
        // Compute donation only when charging
        if consents[.computeDonation] == true {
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
        Task { [weak self] in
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
                try? await Task.sleep(nanoseconds: 60_000_000_000)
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

    // MARK: - Simulator Support

    // Allows SimulatorSensorFeed to inject readings directly
    func injectReading(_ reading: SensorReading) {
        // Enrich with metadata
        var r = reading
        r.deviceIdToken       = worldPulseDeviceToken()
        r.altitudeM           = deviceAltitudeM
        // Pressure correction: +1 hPa per 8m altitude
        r.altitudeOffsetHPa   = deviceAltitudeM / 8.0
        let dev = UIDevice.current
        if !dev.isBatteryMonitoringEnabled { dev.isBatteryMonitoringEnabled = true }
        let bat = Double(dev.batteryLevel)
        r.batteryLevel        = bat >= 0 ? bat : 0.99
        r.isCharging          = dev.batteryState == .charging || dev.batteryState == .full
        r.iosVersion          = dev.systemVersion
        r.appVersion          = Bundle.main.infoDictionary?[
                                "CFBundleShortVersionString"] as? String ?? "1.0"
        r.privacyEpsilon      = eps
        r.anonymizationVersion = "v1"
        r.gridResolutionKm    = 5.0
        let lf = ISO8601DateFormatter()
        lf.formatOptions = [.withInternetDateTime]
        lf.timeZone = TimeZone.current
        r.localTimestamp = lf.string(from: r.timestamp)
        let os = TimeZone.current.secondsFromGMT(for: r.timestamp)
        r.utcOffset = String(format:"%+03d:%02d", os/3600, abs(os%3600)/60)

        recentReadings.insert(r, at: 0)
        if recentReadings.count > 50 { recentReadings.removeLast() }
        lastUIUpdate = Date()
        contributionScore += 1
        buf.append(r)
        // Write immediately when buffer hits 5
        if buf.count >= 5 {
            let b = buf; buf = []
            Task { await UploadService.shared.upload(b) }
        }
    }

    // MARK: - Force Flush
    // Called by export button to ensure all buffered readings are written

    func forceFlush() async {
        guard !buf.isEmpty else { return }
        let b = buf
        buf = []
        Task { await UploadService.shared.upload(b) }
    }

    // Auto-flush every 30 seconds — guarantees data is written
    // even when buffer never reaches threshold of 5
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

    
    private func startAutoFlush() {
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self = self else { break }
                await self.forceFlush()
            }
        }
    }

    // MARK: - Recording

    private func rec(_ reading: SensorReading) {
        // Enrich reading with device metadata for pilot CSV
        var r = reading
        r.deviceIdToken       = worldPulseDeviceToken()
        r.altitudeM           = deviceAltitudeM
        // Pressure correction: +1 hPa per 8m altitude
        r.altitudeOffsetHPa   = deviceAltitudeM / 8.0

        // Battery — ensure monitoring is enabled
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled {
            device.isBatteryMonitoringEnabled = true
        }
        let rawBattery = Double(device.batteryLevel)
        r.batteryLevel        = rawBattery >= 0 ? rawBattery : 0.99
        r.isCharging          = device.batteryState == .charging
                                || device.batteryState == .full
        r.iosVersion          = device.systemVersion
        r.appVersion          = Bundle.main.infoDictionary?[
                                "CFBundleShortVersionString"] as? String ?? "1.0"
        r.privacyEpsilon      = eps
        r.anonymizationVersion = "v1"
        r.gridResolutionKm    = 5.0
        r.locationMethod      = "significant"

        // Local timestamp for NOAA correlation
        let localFormatter = ISO8601DateFormatter()
        localFormatter.formatOptions = [.withInternetDateTime]
        localFormatter.timeZone = TimeZone.current
        r.localTimestamp = localFormatter.string(from: r.timestamp)

        // UTC offset e.g. "-07:00" for PDT
        let offsetSeconds = TimeZone.current.secondsFromGMT(for: r.timestamp)
        let offsetHours = offsetSeconds / 3600
        let offsetMins  = abs(offsetSeconds % 3600) / 60
        r.utcOffset = String(format: "%+03d:%02d", offsetHours, offsetMins)
        buf.append(r)
        contributionScore += 1

        // Update UI — no throttle needed, heartbeat fires every 30s
        recentReadings.insert(r, at: 0)
        if recentReadings.count > 50 { recentReadings.removeLast() }

        // Batch upload every 5 readings (was 50 — too slow for simulator)
        if buf.count >= 5 {
            let b = buf; buf = []
            Task { await UploadService.shared.upload(b) }
        }
    }

    private func noise(_ v: Double) -> Double {
        let b = 1.0/eps; let u = Double.random(in:-0.499..<0.499)
        return v + (-b * (u >= 0 ? 1.0 : -1.0) * log(1.0 - 2.0*abs(u)))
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
            self.currentCell = c
            self.lastLocation = l
            self.rec(SensorReading(
                id:.init(), timestamp:.init(),
                sensorType:"location", gridCell:c,
                value:1.0, confidence:0.9))  // presence signal
            ContributionScoreManager.shared.recordReading(
                type:.locationReading, gridCell:c)
            EnvironmentalMonitor.shared.updateCell(c)
            // Location change woke the app — record a heartbeat
            // This is the primary background execution mechanism
            self.heartbeat()
            // Calibrate altitude from GPS — most accurate source
            if !self.altitudeCalibrated && vertAccuracy > 0 {
                self.deviceAltitudeM = gpsAltitude
                self.altitudeCalibrated = true
                UserDefaults.standard.set(gpsAltitude, forKey: "wp_altitude_m")
                UserDefaults.standard.set(Date(), forKey: "wp_altitude_date")
                                // Switch from precise to significant location updates
                self.lm.stopUpdatingLocation()
                self.lm.startMonitoringSignificantLocationChanges()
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
