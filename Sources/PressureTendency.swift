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
                      win[0].time.timeIntervalSince(start) / 60 <= Double(w) * 60 * (1 - minCoverage)
                else { continue }
                out.append(tendency(win, windowHours: w, end: at))
            }
        }
        return out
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
    private var lastEvaluatedHour: Date?
    private let calendar = Calendar(identifier: .gregorian)

    private init() {}

    /// Called once per stored barometric reading (~1/min). Note: the buffer is
    /// in memory, so after an app relaunch the 3 h window refills from scratch.
    func add(_ sample: PressureSample) {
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
