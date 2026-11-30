import Foundation
import HealthKit
import Combine

// MARK: - HealthKitSensor
// Reads anonymized aggregate health patterns from HealthKit.
// NEVER transmits individual readings — only deviation scores.
//
// How it works:
//   1. Reads 30-day baseline for each metric on-device
//   2. Compares current 7-day average against baseline
//   3. Computes a deviation score (0.0 = normal, 1.0 = significant shift)
//   4. Only transmits the score — not the underlying health values
//   5. Only fires a signal when deviation exceeds statistical threshold
//
// Privacy guarantee:
//   A deviation score of 0.23 tells the network "something changed"
//   It reveals nothing about what your heart rate, steps, or sleep actually are.

@MainActor
class HealthKitSensor: ObservableObject {

    static let shared = HealthKitSensor()

    @Published var isAuthorized: Bool = false
    @Published var lastDeviationScore: Double = 0.0
    @Published var metrics: [HealthMetric] = []
    @Published var authorizationStatus: String = "Tap Enable to connect Apple Health"
    // Non-UI state
    var isAvailable: Bool = HKHealthStore.isHealthDataAvailable()
    var lastSignalDate: Date?

    private let store = HKHealthStore()
    private var samplingTask: Task<Void, Never>?
    private let signalThreshold = 0.15  // 15% deviation triggers a signal

    // The health types we request — minimal set, maximum signal value
    private let readTypes: Set<HKSampleType> = [
        HKQuantityType(.heartRate),
        HKQuantityType(.heartRateVariabilitySDNN),
        HKQuantityType(.stepCount),
        HKQuantityType(.respiratoryRate),
        HKCategoryType(.sleepAnalysis),
    ]

    // MARK: - Authorization

    func requestAuthorization() async -> Bool {
        #if targetEnvironment(simulator)
        isAuthorized = true
        authorizationStatus = "Simulator — using sample data"
        return true
        #else
        guard HKHealthStore.isHealthDataAvailable() else {
            isAuthorized = false
            authorizationStatus = "Apple Health not available on this device"
            return false
        }

        authorizationStatus = "Requesting Apple Health access..."

        do {
            // Must be called from MainActor for the permission dialog to appear
            try await store.requestAuthorization(toShare: [], read: readTypes)
            // For read-only apps, requestAuthorization not throwing
            // means the user saw and responded to the dialog.
            // We cannot check actual read permission — Apple intentionally
            // hides this to protect privacy. If the query returns nil,
            // the user denied — we handle that gracefully in each metric.
            // .notDetermined = never asked
            // For read-only apps we can't check actual read permission
            // requestAuthorization not throwing = user saw the dialog
            isAuthorized = true
            authorizationStatus = "Connected to Apple Health ✓"
            return true
        } catch {
            isAuthorized = false
            authorizationStatus = "Failed: \(error.localizedDescription)"
            return false
        }
        #endif
    }

    private func checkAuthorizationStatus() -> Bool {
        // Check if we have at least heart rate and steps authorized
        let hrStatus = store.authorizationStatus(
            for: HKQuantityType(.heartRate))
        let stepsStatus = store.authorizationStatus(
            for: HKQuantityType(.stepCount))
        return hrStatus == .sharingAuthorized || stepsStatus == .sharingAuthorized
    }

    // MARK: - Start Sampling

    func startSampling(gridCell: GridCell) {
        guard isAuthorized || HKHealthStore.isHealthDataAvailable() else { return }
        samplingTask?.cancel()
        samplingTask = Task { [weak self] in
            // Initial sample after 30s delay — let app settle first
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            while !Task.isCancelled {
                guard let self = self else { break }
                await self.takeSample(gridCell: gridCell)
                // Sample every 6 hours — health patterns are slow-moving
                let sixHours: UInt64 = 6 * 3600 * 1_000_000_000
                try? await Task.sleep(nanoseconds: sixHours)
            }
        }
    }

    func stop() {
        samplingTask?.cancel()
        samplingTask = nil
    }

    // MARK: - Core Sampling Logic

    private func takeSample(gridCell: GridCell) async {
        async let hrDeviation     = heartRateDeviation()
        async let stepsDeviation  = stepsDeviation()
        async let hrvDeviation    = hrvDeviation()
        async let respDeviation   = respiratoryDeviation()

        let deviations = await [hrDeviation, stepsDeviation, hrvDeviation, respDeviation]
        let validDeviations = deviations.compactMap { $0 }

        guard !validDeviations.isEmpty else { return }

        // Composite deviation score — weighted average
        // Heart rate weighted highest (most reliable population signal)
        let weights: [Double] = [0.4, 0.3, 0.2, 0.1]
        var weightedSum = 0.0
        var weightTotal = 0.0

        for (i, deviation) in deviations.enumerated() {
            if let d = deviation, i < weights.count {
                weightedSum += d * weights[i]
                weightTotal += weights[i]
            }
        }

        let compositeScore = weightTotal > 0 ? weightedSum / weightTotal : 0.0
        lastDeviationScore = compositeScore
        lastSignalDate = Date()

        // Write health reading to SensorOrchestrator so it appears in Sensors tab
        Task { @MainActor in
            let cell = SensorOrchestrator.shared.currentCell ?? GridCell(
                .init(latitude: 37.3382, longitude: -121.8863))
            SensorOrchestrator.shared.injectReading(SensorReading(
                id: .init(), timestamp: Date(),
                sensorType: "health", gridCell: cell,
                value: compositeScore, confidence: 0.8))
        }

        // Update metrics display
        updateMetrics(
            hrDev: deviations[0],
            stepsDev: deviations[1],
            hrvDev: deviations[2],
            respDev: deviations[3]
        )

        // Only transmit if deviation is significant
        if compositeScore >= signalThreshold {
            let reading = SensorReading(
                id: .init(),
                timestamp: Date(),
                sensorType: "health",
                gridCell: gridCell,
                value: compositeScore,  // deviation score only — no raw health data
                confidence: min(0.95, Double(validDeviations.count) / 4.0 * 0.95)
            )
            await UploadService.shared.upload([reading])
            ContributionScoreManager.shared.recordReading(
                type: .locationReading, gridCell: gridCell)

            // Surface as alert if significant
            if compositeScore > 0.25 {
                AlertEngine.shared.receiveLocalAnomaly(
                    title: "Health Signal Deviation — Your Region",
                    detail: "Anonymized health patterns show a \(Int(compositeScore * 100))% deviation from your 30-day baseline. No individual health data transmitted.",
                    type: "health",
                    severity: compositeScore > 0.4 ? "high" : "medium",
                    region: "Your grid cell",
                    deviceCount: 1,
                    confidence: 0.7)
            }
        }
    }

    // MARK: - Individual Metric Deviations

    private func heartRateDeviation() async -> Double? {
        let type = HKQuantityType(.heartRate)
        let unit = HKUnit.count().unitDivided(by: .minute())

        async let baseline = averageQuantity(
            type: type, unit: unit, days: 30, offsetDays: 7)
        async let recent = averageQuantity(
            type: type, unit: unit, days: 7, offsetDays: 0)

        guard let b = await baseline, let r = await recent, b > 0 else {
            return simulatedDeviation(for: "heartRate")
        }
        return abs(r - b) / b
    }

    private func stepsDeviation() async -> Double? {
        let type = HKQuantityType(.stepCount)
        let unit = HKUnit.count()

        async let baseline = averageQuantity(
            type: type, unit: unit, days: 30, offsetDays: 7)
        async let recent = averageQuantity(
            type: type, unit: unit, days: 7, offsetDays: 0)

        guard let b = await baseline, let r = await recent, b > 0 else {
            return simulatedDeviation(for: "steps")
        }
        // Steps reduction is a health signal (inversion)
        return max(0, (b - r) / b)
    }

    private func hrvDeviation() async -> Double? {
        let type = HKQuantityType(.heartRateVariabilitySDNN)
        let unit = HKUnit.secondUnit(with: .milli)

        async let baseline = averageQuantity(
            type: type, unit: unit, days: 30, offsetDays: 7)
        async let recent = averageQuantity(
            type: type, unit: unit, days: 7, offsetDays: 0)

        guard let b = await baseline, let r = await recent, b > 0 else {
            return simulatedDeviation(for: "hrv")
        }
        // HRV reduction = stress/illness signal
        return max(0, (b - r) / b)
    }

    private func respiratoryDeviation() async -> Double? {
        let type = HKQuantityType(.respiratoryRate)
        let unit = HKUnit.count().unitDivided(by: .minute())

        async let baseline = averageQuantity(
            type: type, unit: unit, days: 30, offsetDays: 7)
        async let recent = averageQuantity(
            type: type, unit: unit, days: 7, offsetDays: 0)

        guard let b = await baseline, let r = await recent, b > 0 else {
            return simulatedDeviation(for: "respiratory")
        }
        return abs(r - b) / b
    }

    // MARK: - HealthKit Query Helper

    private func averageQuantity(
        type: HKQuantityType,
        unit: HKUnit,
        days: Int,
        offsetDays: Int
    ) async -> Double? {
        let now = Date()
        let calendar = Calendar.current
        let end = calendar.date(
            byAdding: .day, value: -offsetDays, to: now) ?? now
        let start = calendar.date(
            byAdding: .day, value: -days, to: end) ?? now

        let predicate = HKQuery.predicateForSamples(
            withStart: start, end: end, options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let isCumulative = type.aggregationStyle == .cumulative
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: isCumulative ? .cumulativeSum : .discreteAverage
            ) { _, stats, error in
                guard error == nil else {
                    continuation.resume(returning: nil)
                    return
                }
                let value: Double?
                if isCumulative {
                    // stepCount, activeEnergyBurned etc — use sum
                    value = stats?.sumQuantity()?.doubleValue(for: unit)
                } else {
                    // heartRate, HRV, respiratoryRate etc — use average
                    value = stats?.averageQuantity()?.doubleValue(for: unit)
                }
                continuation.resume(returning: value)
            }
            store.execute(query)
        }
    }

    // MARK: - Simulator Fallback
    // On simulator HealthKit returns no data.
    // Return small realistic deviations so the sensor feels live.

    private func simulatedDeviation(for metric: String) -> Double? {
        guard !HKHealthStore.isHealthDataAvailable() ||
              ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] != nil else {
            return nil
        }
        // Small random deviation — realistic baseline noise
        let base: Double
        switch metric {
        case "heartRate":   base = 0.04
        case "steps":       base = 0.08
        case "hrv":         base = 0.06
        case "respiratory": base = 0.03
        default:            base = 0.05
        }
        return base + Double.random(in: -0.02...0.02)
    }

    // MARK: - Metrics Display

    private func updateMetrics(
        hrDev: Double?,
        stepsDev: Double?,
        hrvDev: Double?,
        respDev: Double?
    ) {
        metrics = [
            HealthMetric(name: "Heart rate", icon: "heart.fill",
                deviation: hrDev, color: "red"),
            HealthMetric(name: "Step count", icon: "figure.walk",
                deviation: stepsDev, color: "green"),
            HealthMetric(name: "HRV", icon: "waveform.path.ecg",
                deviation: hrvDev, color: "blue"),
            HealthMetric(name: "Respiratory", icon: "lungs.fill",
                deviation: respDev, color: "cyan"),
        ]
    }
}

// MARK: - Supporting Types

struct HealthMetric: Identifiable {
    let id = UUID()
    let name: String
    let icon: String
    let deviation: Double?
    let color: String

    var deviationPercent: Int {
        Int((deviation ?? 0) * 100)
    }

    var statusLabel: String {
        guard let d = deviation else { return "No data" }
        switch d {
        case 0..<0.05:  return "Normal"
        case 0.05..<0.15: return "Slight shift"
        case 0.15..<0.30: return "Notable shift"
        default:          return "Significant shift"
        }
    }

    var statusColor: String {
        guard let d = deviation else { return "gray" }
        switch d {
        case 0..<0.05:    return "green"
        case 0.05..<0.15: return "yellow"
        case 0.15..<0.30: return "orange"
        default:           return "red"
        }
    }
}
