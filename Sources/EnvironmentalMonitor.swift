import Foundation
import CoreMotion
import AVFoundation
import Combine

@MainActor
class EnvironmentalMonitor: ObservableObject {

    static let shared = EnvironmentalMonitor()

    @Published var recentEvents: [EnvReading] = []
    @Published var currentPressure: Double = 1013.25   // sea level pressure
    @Published var stationPressure: Double = 1013.25   // raw station pressure
    @Published var pressureTrend: String = "Stable"
    @Published var seismicLevel: Double = 0.0
    @Published var acousticLevel: Double = 0.0
    @Published var isMonitoring = false
    /// False when microphone access is denied/unavailable. In that case no
    /// acoustic readings are recorded and acousticLevel stays 0.
    @Published var audioAvailable = true
    /// Set by SensorOrchestrator before startMonitoring(); when false the
    /// microphone is never used or requested.
    var audioAllowed = false
    /// When the phone last became stationary (nil while moving/unknown).
    @Published private(set) var stillSince: Date?

    private let alt = CMAltimeter()
    private let mm = CMMotionManager()
    private let activityManager = CMMotionActivityManager()
    private var audioEng: AVAudioEngine?
    private var audioSamplingTask: Task<Void, Never>?
    private var ph: [Double] = []
    private var lastBaroInjectTime: Date = .distantPast
    private var lastBaroProcessTime: Date = .distantPast
    private var lastStoredStationPressure: Double?
    private var cell: GridCell?
    private let eps = 0.1
    private var isInVehicle = false
    private var isStationary = false
    /// Latest CMMotionActivity as "<activity>/<confidence>", saved with every
    /// reading so stationary-only (motion-gated) analysis can be done later
    /// on the same data as the ungated baseline.
    private(set) var motionState: String = "unknown"
    private var lastSeisEventTime: Date = .distantPast
    private var recentAccel: [(x: Double, y: Double, z: Double)] = []

    private init() {}

    // MARK: - Start / Stop

    func startMonitoring(cell: GridCell? = nil) {
        if let c = cell { self.cell = c }
        guard !isMonitoring else {
            if let c = cell { self.cell = c }
            return
        }
        isMonitoring = true
        startActivityMonitoring()
        startBaro()
        startSeis()
        guard audioAllowed else {
            markAudioUnavailable()
            return
        }
        #if targetEnvironment(simulator)
        startAcou()
        #else
        // Check actual microphone permission before starting real audio
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            startAcou()
        case .undetermined:
            session.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.startAcou()
                    } else {
                        self.markAudioUnavailable()
                    }
                }
            }
        case .denied:
            markAudioUnavailable()
        @unknown default:
            markAudioUnavailable()
        }
        #endif
    }

    func updateCell(_ cell: GridCell) {
        self.cell = cell
        if !isMonitoring { startMonitoring(cell: cell) }
    }

    func stop() {
        alt.stopRelativeAltitudeUpdates()
        mm.stopDeviceMotionUpdates()
        activityManager.stopActivityUpdates()
        audioSamplingTask?.cancel()
        audioEng?.stop()
        audioEng = nil
        isMonitoring = false
    }

    // MARK: - Activity

    private func startActivityMonitoring() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        refreshStillness()
        activityManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity = activity else { return }
            let state = Self.describe(activity)
            DispatchQueue.main.async { [weak self] in
                self?.isInVehicle  = activity.automotive
                self?.isStationary = activity.stationary
                self?.motionState  = state
                self?.refreshStillness()
            }
        }
    }

    /// Rebuilds `stillSince` from the motion coprocessor's activity history
    /// instead of from the moment this process saw its first "stationary"
    /// update. The old way restarted at 0 every time the app was relaunched
    /// or the screen was woken (a tap often yields a brief non-stationary
    /// update). Uses the same 3-minute gap tolerance as the pressure-change
    /// epochs, so the screen agrees with what the science uses.
    func refreshStillness() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        let now = Date()
        activityManager.queryActivityStarting(from: now.addingTimeInterval(-24 * 3600),
                                              to: now, to: .main) { [weak self] acts, _ in
            let segs = (acts ?? []).map { (start: $0.startDate, stationary: $0.stationary) }
            let since = Self.stillStart(segs, now: Date())
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // History can lag a few seconds behind the live update; if it
                // is empty, fall back to the live state.
                if segs.isEmpty {
                    if self.isStationary { if self.stillSince == nil { self.stillSince = Date() } }
                    else { self.stillSince = nil }
                } else if self.stillSince != since {
                    self.stillSince = since
                }
            }
        }
    }

    /// Start of the current still period from consecutive activity segments
    /// (each lasts until the next one starts; the last lasts until `now`).
    /// Non-stationary stretches of up to `maxGapMinutes` are tolerated.
    /// Returns nil when the phone is moving now.
    nonisolated static func stillStart(_ segs: [(start: Date, stationary: Bool)],
                                       now: Date,
                                       maxGapMinutes: Double = PressureTendency.maxGapMinutes) -> Date? {
        let s = segs.sorted { $0.start < $1.start }
        guard !s.isEmpty else { return nil }
        let maxGap = maxGapMinutes * 60
        var candidate: Date?
        var movingRun: TimeInterval = 0
        for i in stride(from: s.count - 1, through: 0, by: -1) {
            let end = i + 1 < s.count ? s[i + 1].start : now
            let dur = max(0, end.timeIntervalSince(s[i].start))
            if s[i].stationary {
                candidate = s[i].start
                movingRun = 0
            } else {
                movingRun += dur
                if movingRun > maxGap { break }
            }
        }
        return candidate
    }

    nonisolated private static func describe(_ a: CMMotionActivity) -> String {
        let kind: String
        if a.automotive      { kind = "automotive" }
        else if a.cycling    { kind = "cycling" }
        else if a.running    { kind = "running" }
        else if a.walking    { kind = "walking" }
        else if a.stationary { kind = "stationary" }
        else                 { kind = "unknown" }
        let conf: String
        switch a.confidence {
        case .high:   conf = "high"
        case .medium: conf = "medium"
        default:      conf = "low"
        }
        return "\(kind)/\(conf)"
    }

    // MARK: - Barometric

    private func startBaro() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }
        alt.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
            guard let d = d else { return }
            // Process at most every 10 s. CMAltimeter delivers roughly once a
            // second; handling every sample kept the CPU busy for no gain.
            // (This also makes the 30-sample trend window ~5 min instead of
            // ~30 s, which is closer to a meteorological pressure tendency.)
            let now = Date()
            guard let self, now.timeIntervalSince(self.lastBaroProcessTime) >= 10 else { return }
            self.lastBaroProcessTime = now
            let stationH = d.pressure.doubleValue * 10.0  // raw station pressure
            // Normalize to sea level: +1 hPa per 8m altitude
            let altOffset = SensorOrchestrator.shared.deviceAltitudeM / 8.0
            let seaLevelH = stationH + altOffset
            Task { @MainActor [weak self] in
                self?.stationPressure = stationH
                self?.processBaro(seaLevelH)
            }
        }
    }

    private func processBaro(_ h: Double) {
        currentPressure = h
        ph.append(h)
        if ph.count > 30 { ph.removeFirst() }

        // Write barometric reading to Sensors tab every 10 samples
        let now = Date()
        if now.timeIntervalSince(lastBaroInjectTime) >= 60.0, let c = cell {
            lastBaroInjectTime = now
            // Quality from measured data (was a fixed 0.88 on every reading).
            let noise = ReadingQuality.detrendedNoise(ph)
            let step = lastStoredStationPressure.map { self.stationPressure - $0 }
            lastStoredStationPressure = self.stationPressure
            var baroReading = SensorReading(
                id:.init(), timestamp:Date(),
                sensorType:"barometric", gridCell:c,
                value:h/1100.0,
                confidence: ReadingQuality.confidence(
                    noiseHPa: noise, motionState: motionState, stepHPa: step))
            baroReading.stationPressureHPa = self.stationPressure
            baroReading.seaLevelPressureHPa = h
            baroReading.pressureNoiseHPa = noise ?? -1   // -1 = not enough samples yet
            SensorOrchestrator.shared.injectReading(baroReading)
            // Same sample feeds the on-device pressure-tendency computation.
            PressureTendencyEngine.shared.add(PressureSample(
                time: baroReading.timestamp,
                pressureHPa: self.stationPressure,
                motion: motionState))
        }

        guard ph.count >= 5, let c = cell else { return }
        let t = (ph.last ?? h) - (ph.first ?? h)
        let prevTrend = pressureTrend
        pressureTrend = t < -0.5 ? "Falling" : t > 0.5 ? "Rising" : "Stable"

        // Weather front — rapid trend reversal
        if prevTrend == "Falling" && pressureTrend == "Rising" ||
           prevTrend == "Rising" && pressureTrend == "Falling" {
            let magnitude = min(1.0, abs(t) / 5.0)
            if let c = cell {
                rec(EnvReading(id:.init(), timestamp:.init(),
                    eventType: .weatherFront, magnitude: magnitude,
                    rawValue: h, unit: "hPa", gridCell: c, confidence: 0.75))
            }
        }

        if abs(t) > 1.5 {
            let evtType: EnvEventType = t < 0 ? .barometricDrop : .barometricSpike
            let magnitude = min(1.0, abs(t) / 5.0)
            rec(EnvReading(id:.init(), timestamp:.init(),
                eventType: evtType, magnitude: magnitude,
                rawValue: h, unit: "hPa", gridCell: c, confidence: 0.85))
            AlertEngine.shared.receiveLocalAnomaly(
                title: t < 0 ? "Rapid Pressure Drop" : "Pressure Surge",
                detail: "Barometric pressure \(t < 0 ? "dropping" : "rising") \(String(format:"%.1f", abs(t))) hPa.",
                type: "weather", severity: abs(t) > 3.0 ? "high" : "medium",
                region: "Your grid cell", deviceCount: 1, confidence: 0.85)
        }
    }

    // MARK: - Seismic

    private func startSeis() {
        // Motion data is fed from SensorOrchestrator via processMotion()
        // This avoids dual CMMotionManager conflict on real device
    }

    // Called by SensorOrchestrator with each motion reading
    // mag is total acceleration magnitude from MotionProcessor
    func processMotionMag(mag: Double) {
        // mag already has gravity component included
        // subtract 1.0g (gravity) to get user acceleration
        let userMag = max(0.0, mag - 1.0)

        seismicLevel = min(1.0, userMag / 2.0)
        guard isInVehicle == false else { return }

        let now = Date()
        guard now.timeIntervalSince(lastSeisEventTime) > 1.5 else { return }

        guard let c = cell else { return }
        // Thresholds:
        // 0.08g = too sensitive — triggers on phone handling
        // 0.5g  = firm shake / dropped phone
        // 1.0g  = strong deliberate shake
        // 2.0g+ = real earthquake candidate
        // 2.0g threshold — pipeline only, no UI events, no alerts
        // Seismic hidden until cross-device correlation available
        if userMag > 2.0 {
            lastSeisEventTime = now
            let magnitude = min(1.0, userMag / 3.0)
            let confidence = min(1.0, userMag / 1.0)
            // Inject into data pipeline for CSV export only
            SensorOrchestrator.shared.injectReading(SensorReading(
                id: .init(), timestamp: Date(),
                sensorType: "seismic", gridCell: c,
                value: magnitude, confidence: confidence))
        }
    }

    // MARK: - Audio

    private func startAcou() {
        audioSamplingTask?.cancel()
        audioSamplingTask = Task { [weak self] in
            // Check cancellation explicitly: `try? Task.sleep` swallows the
            // CancellationError, so without this the loop never stopped.
            while !Task.isCancelled, self?.isMonitoring == true {
                let policy = BatteryPolicy.shared
                let duration = policy.audioSampleDuration
                let interval = policy.audioSampleInterval
                guard duration > 0, interval > 0 else {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    continue
                }
                await self?.takeAudioSample(duration: duration)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    /// Stop periodic microphone sampling (used while the app is backgrounded).
    func pauseAudio() {
        audioSamplingTask?.cancel()
        audioSamplingTask = nil
    }

    /// Resume microphone sampling if it is available and permitted.
    func resumeAudio() {
        guard isMonitoring, audioAvailable, audioSamplingTask == nil else { return }
        #if targetEnvironment(simulator)
        startAcou()
        #else
        if AVAudioSession.sharedInstance().recordPermission == .granted {
            startAcou()
        }
        #endif
    }

    /// Microphone not available: record nothing. (Previously this injected
    /// random values labeled as real "audio" readings.)
    private func markAudioUnavailable() {
        audioSamplingTask?.cancel()
        audioAvailable = false
        acousticLevel = 0
    }

    private func takeAudioSample(duration: TimeInterval) async {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .mixWithOthers)
            try session.setActive(true)
        } catch { return }
        try? await Task.sleep(nanoseconds: 200_000_000)
        let engine = AVAudioEngine()
        let inp = engine.inputNode
        let fmt = inp.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
            try? session.setActive(false); return
        }
        audioEng = engine
        var maxDB = -160.0
        inp.installTap(onBus: 0, bufferSize: 4096, format: fmt) { buf, _ in
            guard let ch = buf.floatChannelData?[0], buf.frameLength > 0 else { return }
            let n = Int(buf.frameLength)
            var sum = 0.0
            for i in 0..<n { let v = Double(ch[i]); sum += v*v }
            let rms = sqrt(sum / Double(n))
            guard rms > 0 else { return }
            maxDB = max(maxDB, 20.0 * log10(rms))
        }
        do { try engine.start() } catch {
            inp.removeTap(onBus: 0); audioEng = nil
            try? session.setActive(false); return
        }
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        engine.stop(); inp.removeTap(onBus: 0); audioEng = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        let db = maxDB
        let audioLevel = max(0, min(1, (db + 100) / 100))
        acousticLevel = audioLevel

        // Inject audio reading into Sensors tab
        guard let c = cell else { return }
        SensorOrchestrator.shared.injectReading(SensorReading(
            id:.init(), timestamp:Date(),
            sensorType:"audio", gridCell:c,
            value:audioLevel, confidence:0.85))

        if db > 75 {
            rec(EnvReading(id:.init(), timestamp:.init(),
                eventType: .acousticImpact,
                magnitude: min(1.0, (db-75)/40), rawValue: db,
                unit: "dB", gridCell: c, confidence: min(1.0, (db-75)/30)))
        }
    }

    // MARK: - Event Recording

    private func rec(_ r: EnvReading) {
        if let last = recentEvents.first,
           last.eventType == r.eventType,
           Date().timeIntervalSince(last.timestamp) < 0.3 {
            if r.magnitude > last.magnitude {
                recentEvents[0] = r
                SensorOrchestrator.shared.objectWillChange.send()
            }
            return
        }
        recentEvents.insert(r, at: 0)
        if recentEvents.count > 50 { recentEvents.removeLast() }
        var reading = SensorReading(
            id: r.id, timestamp: r.timestamp,
            sensorType: r.eventType.rawValue,
            gridCell: r.gridCell, value: r.magnitude,
            confidence: r.confidence)
        reading.eventTriggered = true
        reading.eventType = r.eventType.rawValue
        // Inject into SensorOrchestrator, which persists and uploads it.
        // (Previously also uploaded directly here, creating duplicates.)
        SensorOrchestrator.shared.injectReading(reading)
    }

    private func noise(_ v: Double) -> Double {
        let b = 1.0 / eps
        let u = Double.random(in: -0.499..<0.499)
        return v + (-b * (u >= 0 ? 1.0 : -1.0) * log(1.0 - 2.0*abs(u)))
    }
}
