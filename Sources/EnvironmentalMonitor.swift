import Foundation
import CoreMotion
import Combine

/// Barometer + motion-activity monitor. Records one barometric reading per
/// minute and feeds the on-device pressure-tendency engine. (Sound level,
/// accelerometer "seismic" sampling and local pressure "spike"/front events
/// were removed in build 12: spikes fired on height changes, not weather.)
@MainActor
class EnvironmentalMonitor: ObservableObject {

    static let shared = EnvironmentalMonitor()

    @Published var currentPressure: Double = 1013.25   // sea level pressure
    @Published var stationPressure: Double = 1013.25   // raw station pressure
    @Published var isMonitoring = false
    /// When the phone last became stationary (nil while moving/unknown).
    @Published private(set) var stillSince: Date?

    private let alt = CMAltimeter()
    private let activityManager = CMMotionActivityManager()
    private var ph: [Double] = []
    private var lastBaroInjectTime: Date = .distantPast
    private var lastBaroProcessTime: Date = .distantPast
    private var lastStoredStationPressure: Double?
    private var cell: GridCell?
    private var isInVehicle = false
    private var isStationary = false
    /// Latest CMMotionActivity as "<activity>/<confidence>", saved with every
    /// reading so stationary-only (motion-gated) analysis can be done later
    /// on the same data as the ungated baseline.
    private(set) var motionState: String = "unknown"

    private init() {}

    // MARK: - Start / Stop

    func startMonitoring(cell: GridCell? = nil) {
        if let c = cell { self.cell = c }
        guard !isMonitoring else { return }
        isMonitoring = true
        startActivityMonitoring()
        startBaro()
    }

    func updateCell(_ cell: GridCell) {
        self.cell = cell
        if !isMonitoring { startMonitoring(cell: cell) }
    }

    func stop() {
        alt.stopRelativeAltitudeUpdates()
        activityManager.stopActivityUpdates()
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

        // Store one barometric reading per minute.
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
    }
}
