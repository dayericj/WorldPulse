import Foundation

// MARK: - Pressure tendency (on-device)
//
// Turns the ~1/min station-pressure log into pressure-change observations:
// the change over the last 1 h and 3 h, measured only while the phone has
// been continuously stationary, with a statistical uncertainty.
//
// This mirrors tools/tendency_reference.py line for line. Keep them in sync:
// the reference script recomputes these observations from exported data and
// reports any mismatch (parity check).
//
// Why stationary-only: when a phone moves (stairs, elevator, car, different
// room/building) its altitude and indoor offset can change. Inside one
// stationary period a constant offset cancels out of the change. Varying
// effects (HVAC cycling, doors, drift, undetected small moves) do not cancel;
// sample-to-sample steps are flagged so they can be studied.

struct PressureSample: Sendable {
    let time: Date
    let pressureHPa: Double     // station pressure (no altitude reduction)
    let motion: String          // e.g. "stationary/high"
}

struct TendencyObservation: Sendable, Equatable {
    let windowHours: Int
    let end: Date
    let deltaHPa: Double        // pressure change over the window
    let uncertaintyHPa: Double  // standard error of the change
    let sampleCount: Int
    let stepCount: Int          // sample-to-sample jumps > stepFlagHPa
}

enum PressureTendency {
    static let maxGapMinutes = 3.0
    static let minCoverage = 0.8
    /// The stationary period must start within this many minutes of the
    /// window start. Without it a 3 h observation could come from a ~2.4 h
    /// epoch stretched to 3 h, which missed by 0.12 hPa during an
    /// accelerating rise (build 10 test). Only binds for 3 h: 80% coverage
    /// already limits the 1 h lag to 12 min.
    static let maxStartLagMinutes = 15.0
    static let stepFlagHPa = 0.25
    static let windowsHours = [1, 3]

    /// Maximal runs of stationary samples with no gap longer than maxGapMinutes.
    static func stationaryEpochs(_ samples: [PressureSample]) -> [[PressureSample]] {
        var epochs: [[PressureSample]] = []
        var cur: [PressureSample] = []
        for s in samples {
            let still = s.motion.hasPrefix("stationary")
            if let last = cur.last,
               !still || s.time.timeIntervalSince(last.time) / 60 > maxGapMinutes {
                epochs.append(cur)
                cur = []
            }
            if still { cur.append(s) }
        }
        if !cur.isEmpty { epochs.append(cur) }
        return epochs
    }

    private static func median(_ sorted: [Double]) -> Double {
        let m = sorted.count
        if m == 0 { return 0 }
        return m % 2 == 1 ? sorted[m / 2] : 0.5 * (sorted[m / 2 - 1] + sorted[m / 2])
    }

    /// Theil-Sen line: slope = median of pairwise slopes; intercept = median
    /// of (p - slope * t). Robust to occasional steps.
    static func theilSen(_ ts: [Double], _ ps: [Double]) -> (slope: Double, intercept: Double) {
        var slopes: [Double] = []
        slopes.reserveCapacity(ts.count * (ts.count - 1) / 2)
        for i in 0..<ts.count {
            for j in (i + 1)..<ts.count where ts[j] - ts[i] > 0 {
                slopes.append((ps[j] - ps[i]) / (ts[j] - ts[i]))
            }
        }
        let slope = median(slopes.sorted())
        let intercept = median(zip(ts, ps).map { $1 - slope * $0 }.sorted())
        return (slope, intercept)
    }

    static func tendency(_ win: [PressureSample], windowHours: Int, end: Date) -> TendencyObservation {
        let t0 = win[0].time
        let ts = win.map { $0.time.timeIntervalSince(t0) / 3600 }   // hours
        let ps = win.map(\.pressureHPa)
        let (slope, intercept) = theilSen(ts, ps)
        let n = Double(ts.count)
        let resid = zip(ts, ps).map { $1 - (slope * $0 + intercept) }
        let tm = ts.reduce(0, +) / n
        let sxx = ts.reduce(0) { $0 + ($1 - tm) * ($1 - tm) }
        let s = (resid.reduce(0) { $0 + $1 * $1 } / max(n - 2, 1)).squareRoot()
        let seSlope = sxx > 0 ? s / sxx.squareRoot() : .infinity
        let steps = zip(ps, ps.dropFirst()).filter { abs($1 - $0) > stepFlagHPa }.count
        return TendencyObservation(
            windowHours: windowHours, end: end,
            deltaHPa: slope * Double(windowHours),
            uncertaintyHPa: seSlope * Double(windowHours),
            sampleCount: ts.count, stepCount: steps)
    }

    /// Observations ending at `at`. Expects ~1 sample per minute.
    static func evaluate(_ samples: [PressureSample], at: Date) -> [TendencyObservation] {
        var out: [TendencyObservation] = []
        for ep in stationaryEpochs(samples.filter { $0.time <= at }) {
            guard let lastT = ep.last?.time,
                  lastT >= at.addingTimeInterval(-maxGapMinutes * 60) else { continue }  // not current
            for w in windowsHours {
                let start = at.addingTimeInterval(-Double(w) * 3600)
                let win = ep.filter { $0.time >= start }
                guard win.count >= 3,
                      Double(win.count) >= minCoverage * Double(w) * 60 * 0.95,
                      win[0].time.timeIntervalSince(start) / 60
                          <= min(Double(w) * 60 * (1 - minCoverage), maxStartLagMinutes)
                else { continue }
                out.append(tendency(win, windowHours: w, end: at))
            }
        }
        return out
    }
}

// MARK: - Per-reading quality

/// Quality of one stored pressure reading. `noiseHPa` is a measured error
/// bar (scatter of the last ~5 min of 10-second samples around a straight
/// line). `confidence` (0-1) combines it with motion state and sudden jumps
/// for display/ranking; the scientific field is noiseHPa.
enum ReadingQuality {
    /// Standard deviation of residuals after removing a linear trend.
    /// Samples are assumed evenly spaced (10 s). Needs >= 5 samples.
    static func detrendedNoise(_ xs: [Double]) -> Double? {
        let n = xs.count
        guard n >= 5 else { return nil }
        let ts = (0..<n).map(Double.init)
        let tm = ts.reduce(0, +) / Double(n)
        let xm = xs.reduce(0, +) / Double(n)
        var sxx = 0.0, sxy = 0.0
        for i in 0..<n { sxx += (ts[i] - tm) * (ts[i] - tm); sxy += (ts[i] - tm) * (xs[i] - xm) }
        let slope = sxx > 0 ? sxy / sxx : 0
        var ss = 0.0
        for i in 0..<n { let r = xs[i] - (xm + slope * (ts[i] - tm)); ss += r * r }
        return (ss / Double(n - 2)).squareRoot()
    }

    /// Stationary readings are most trustworthy; moving phones change altitude.
    static func motionFactor(_ state: String) -> Double {
        switch state {
        case "stationary/high":   return 1.0
        case "stationary/medium": return 0.9
        case "stationary/low":    return 0.8
        default:
            if state.hasPrefix("automotive") { return 0.3 }
            if state.hasPrefix("walking") || state.hasPrefix("running")
                || state.hasPrefix("cycling") { return 0.4 }
            return 0.6   // unknown
        }
    }

    /// noise 0.027 hPa (still phone) -> ~0.93; 0.18 hPa (moving) -> ~0.24.
    /// A jump > 0.25 hPa since the previous stored reading halves it.
    static func confidence(noiseHPa: Double?, motionState: String, stepHPa: Double?) -> Double {
        let noiseFactor = noiseHPa.map { 1 / (1 + ($0 / 0.1) * ($0 / 0.1)) } ?? 0.7
        let stepFactor = (stepHPa.map { abs($0) > PressureTendency.stepFlagHPa } ?? false) ? 0.5 : 1.0
        let c = motionFactor(motionState) * noiseFactor * stepFactor
        return (min(0.99, max(0.05, c)) * 1000).rounded() / 1000
    }
}

// MARK: - Engine: buffers samples and emits observations hourly

@MainActor
final class PressureTendencyEngine: ObservableObject {
    static let shared = PressureTendencyEngine()

    @Published private(set) var latest1h: TendencyObservation?
    @Published private(set) var latest3h: TendencyObservation?
    @Published private(set) var todayCount = 0
    private var countDay = Date()

    private var buffer: [PressureSample] = []
    private var restoreStarted = false
    private var lastEvaluatedHour: Date?
    private let calendar = Calendar(identifier: .gregorian)

    private init() {}

    /// Called once per stored barometric reading (~1/min). Note: the buffer is
    /// in memory, so after an app relaunch the 3 h window refills from scratch.
    func add(_ sample: PressureSample) {
        restoreIfNeeded()
        buffer.append(sample)
        let keepFrom = sample.time.addingTimeInterval(-3.25 * 3600)
        if let first = buffer.first, first.time < keepFrom {
            buffer.removeAll { $0.time < keepFrom }
        }

        // Evaluate at each top of the hour, using samples up to that moment.
        guard let hourStart = calendar.dateInterval(of: .hour, for: sample.time)?.start else { return }
        if let last = lastEvaluatedHour, hourStart <= last { return }
        if lastEvaluatedHour == nil {           // first sample after launch: start fresh
            lastEvaluatedHour = hourStart
            return
        }
        lastEvaluatedHour = hourStart
        for obs in PressureTendency.evaluate(buffer, at: hourStart) {
            record(obs)
        }
    }

    /// After an app relaunch the in-memory buffer is empty. Refill it once from
    /// readings already saved on disk, so the next hourly evaluation sees the
    /// full 3 h window instead of only post-launch samples. (No backfill of
    /// evaluations missed while the app wasn't running.)
    /// Also restores the latest saved 1 h / 3 h observations (last 24 h) so the
    /// Pressure tab shows them after a relaunch instead of "no trend yet".
    func restoreIfNeeded() {
        guard !restoreStarted else { return }
        restoreStarted = true
        let now = Date()
        let since = now.addingTimeInterval(-3.25 * 3600)
        Task { [weak self] in
            let saved = await ReadingStore.shared.readings(sensorType: "barometric", since: since)
            let samples = saved
                .filter { $0.stationPressureHPa > 0 }
                .map { PressureSample(time: $0.timestamp, pressureHPa: $0.stationPressureHPa,
                                      motion: $0.motionState) }
            self?.merge(samples)

            let obs = await ReadingStore.shared
                .readings(sensorType: "pressure_tendency", since: now.addingTimeInterval(-24 * 3600))
                .map { TendencyObservation(windowHours: $0.tendencyWindowHours, end: $0.timestamp,
                                           deltaHPa: $0.value, uncertaintyHPa: $0.tendencyUncertaintyHPa,
                                           sampleCount: $0.tendencySampleCount, stepCount: $0.tendencyStepCount) }
            self?.restoreLatest(obs)
        }
    }

    private func restoreLatest(_ obs: [TendencyObservation]) {
        let sorted = obs.sorted { $0.end < $1.end }
        if let o = sorted.last(where: { $0.windowHours == 1 }), latest1h.map({ $0.end < o.end }) ?? true { latest1h = o }
        if let o = sorted.last(where: { $0.windowHours == 3 }), latest3h.map({ $0.end < o.end }) ?? true { latest3h = o }
        let today = sorted.filter { calendar.isDate($0.end, inSameDayAs: Date()) }.count
        if today > todayCount { todayCount = today; countDay = Date() }
    }

    private func merge(_ saved: [PressureSample]) {
        // Saved timestamps are whole seconds (ISO-8601), so compare by second.
        let have = Set(buffer.map { Int($0.time.timeIntervalSince1970) })
        let older = saved.filter { !have.contains(Int($0.time.timeIntervalSince1970)) }
        buffer = (older + buffer).sorted { $0.time < $1.time }
    }

    private func record(_ obs: TendencyObservation) {
        guard let cell = SensorOrchestrator.shared.currentCell else { return }
        if !calendar.isDate(countDay, inSameDayAs: obs.end) {
            countDay = obs.end
            todayCount = 0
        }
        todayCount += 1
        if obs.windowHours == 1 { latest1h = obs } else if obs.windowHours == 3 { latest3h = obs }
        // Confidence heuristic for display/ranking only; the scientific fields
        // are deltaHPa and uncertaintyHPa.
        let base = max(0.1, min(0.95, 1 - obs.uncertaintyHPa / 0.5))
        var r = SensorReading(
            id: .init(), timestamp: obs.end,
            sensorType: "pressure_tendency", gridCell: cell,
            value: obs.deltaHPa, confidence: obs.stepCount > 0 ? base * 0.7 : base)
        r.tendencyWindowHours = obs.windowHours
        r.tendencyUncertaintyHPa = obs.uncertaintyHPa
        r.tendencySampleCount = obs.sampleCount
        r.tendencyStepCount = obs.stepCount
        SensorOrchestrator.shared.injectReading(r)
    }
}
