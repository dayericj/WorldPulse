import Foundation
import HealthKit
import Combine

// MARK: - WellnessEngine
// Lightweight wellness scoring — computes once per session,...
// refreshes every 6 hours. Never runs parallel HealthKit queries.
// Sequential scoring keeps memory and CPU minimal.

@MainActor
class WellnessEngine: ObservableObject {

    static let shared = WellnessEngine()

    @Published var todayScore: WellnessScore?
    @Published var weekHistory: [WellnessScore] = []
    @Published var isComputing: Bool = false

    // Non-published — no SwiftUI diff needed
    var lastComputedAt: Date?
    @Published var airQuality: AirQualityReading?
    var communitySignal: CommunityWellnessSignal?

    private let store = HKHealthStore()
    private let storageKey  = "wp_wellness_v1"
    private let historyKey  = "wp_wellness_history_v1"
    private var timerTask: Task<Void, Never>?
    private var isInitialized = false

    // MARK: - Init
    // Load from cache only — do NOT compute on init

    init() {
        loadHistory()
        // Start 6-hour refresh timer
        startTimer()
    }

    // MARK: - Public API

    // Call this explicitly — never from init
    func computeNow() async {
        // Ensure HealthKit is sampling before computing wellness
        let cell = SensorOrchestrator.shared.currentCell ?? GridCell(
            .init(latitude: 37.3382, longitude: -121.8863))
        if HealthKitSensor.shared.isAuthorized,
           HealthKitSensor.shared.lastSignalDate == nil {
            HealthKitSensor.shared.startSampling(gridCell: cell)
        }
        guard !isComputing else { return }
        isComputing = true

        // Sequential — not parallel — to keep memory flat
        let acoustic  = await acousticScore()
        let activity  = await activityScore()
        let sleep     = await sleepScore()
        let fatigue   = await fatigueScore()
        let air       = await airScore()
        let connect   = connectivityScore()

        let components = WellnessComponents(
            acoustic:    acoustic,
            activity:    activity,
            sleep:       sleep,
            fatigue:     fatigue,
            airQuality:  air,
            connectivity: connect
        )

        let weighted =
            acoustic  * 0.15 +
            activity  * 0.20 +
            sleep     * 0.25 +
            fatigue   * 0.20 +
            air       * 0.10 +
            connect   * 0.10

        let composite = min(100, max(0, weighted * 100))
        let trend = computeTrend(composite)

        let score = WellnessScore(
            date: Date(),
            composite: composite,
            components: components,
            trend: trend)

        todayScore = score
        lastComputedAt = Date()
        isComputing = false
        saveScore(score)

        // Fire wellness alert if score dropped significantly
        checkWellnessAlert(score: score)

        // Contribute to network — fire and forget
        if let cell = SensorOrchestrator.shared.currentCell {
            Task {
                let reading = SensorReading(
                    id:.init(), timestamp:Date(),
                    sensorType:"wellness", gridCell:cell,
                    value:composite/100.0, confidence:0.8)
                await UploadService.shared.upload([reading])
            }
        }
    }

    // Only compute if stale (>1 hour old)
    func computeIfStale() async {
        if let last = lastComputedAt {
            // Only recompute if more than 1 hour since last compute
            if Date().timeIntervalSince(last) < 3600 { return }
        }
        await computeNow()
    }

    // MARK: - Wellness Alerts

    private func checkWellnessAlert(score: WellnessScore) {
        // Only alert if score is poor or declining significantly
        guard score.composite < 55 || score.trend == .declining else { return }

        // Find the worst component to report
        let worst = score.components.asArray
            .min(by: { $0.value < $1.value })

        let title: String
        let detail: String
        let severity: String

        if score.composite < 40 {
            title = "Low Wellness Signal — Your Location"
            detail = "Your wellness score is \(Int(score.composite))/100. Worst signal: \(worst?.name ?? "multiple factors"). Consider rest and reducing environmental stressors."
            severity = "high"
        } else if score.composite < 55 {
            title = "Wellness Dip Detected — Your Location"
            detail = "Wellness score at \(Int(score.composite))/100. \(worst?.name ?? "Key signals") below baseline. This may indicate early fatigue or environmental stress."
            severity = "medium"
        } else {
            title = "Declining Wellness Trend — Your Location"
            detail = "Wellness score trending down to \(Int(score.composite))/100. Early intervention recommended."
            severity = "low"
        }

        AlertEngine.shared.receiveLocalAnomaly(
            title: title,
            detail: detail,
            type: "health",
            severity: severity,
            region: "Your grid cell",
            deviceCount: 1,
            confidence: 0.75)

        // Also add to named events feed for significant drops
        if score.composite < 45 {
            let event = NamedEvent(
                id: .init(),
                timestamp: Date(),
                eventTitle: "Personal Wellness Alert — \(Int(score.composite))/100",
                eventDetail: detail,
                regionDescription: "Your grid cell",
                sensorType: "health",
                contributingDevices: 1,
                severity: score.composite < 40 ? .major : .significant,
                officialConfirmation: nil,
                userContributed: true)
            NamedEventFeedManager.shared.events.insert(event, at: 0)
        }
    }

    func fetchAirQuality(for gridCell: GridCell) {
        let hour = Calendar.current.component(.hour, from: Date())
        let base = (hour >= 7 && hour <= 9) ||
                   (hour >= 17 && hour <= 19) ? 65 : 42
        let aqi  = base + Int.random(in: -10...15)
        airQuality = AirQualityReading(
            aqi: aqi,
            category: aqiCategory(aqi),
            primaryPollutant: aqi > 100 ? "PM2.5" : "O3",
            timestamp: Date())
        // Trigger recompute so wellness score includes air quality
        Task { await computeIfStale() }
    }

    // MARK: - Component Scores (sequential, not parallel)

    private func acousticScore() async -> Double {
        let level = EnvironmentalMonitor.shared.acousticLevel
        return max(0, min(1, 1.0 - level))
    }

    private func activityScore() async -> Double {
        guard HKHealthStore.isHealthDataAvailable() else {
            return simulated(base:0.65, variance:0.10)
        }
        let type = HKQuantityType(.stepCount)
        guard let steps = await querySum(
            type:type, unit:.count(), days:1) else {
            return simulated(base:0.65, variance:0.10)
        }
        return min(1.0, steps / 8000.0)
    }

    private func sleepScore() async -> Double {
        guard HKHealthStore.isHealthDataAvailable() else {
            print("WorldPulse wellness: sleep returned nil — using simulated")
            print("WorldPulse wellness: sleep returned nil — using simulated")
            return simulated(base:0.70, variance:0.10)
        }
        let type = HKCategoryType(.sleepAnalysis)
        let end   = Date()
        let start = Calendar.current.date(
            byAdding:.hour, value:-30, to:end) ?? end
        let pred  = HKQuery.predicateForSamples(
            withStart:start, end:end, options:.strictStartDate)

        return await withCheckedContinuation { cont in
            let q = HKSampleQuery(
                sampleType:type, predicate:pred,
                limit:HKObjectQueryNoLimit,
                sortDescriptors:nil
            ) { _, samples, error in
                guard let s = samples as? [HKCategorySample] else {
                        let fallback = 0.70 + Double.random(in:-0.10...0.10)
                    cont.resume(returning: max(0, min(1, fallback)))
                    return
                }
                let asleep: Set<Int> = [
                    HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                    HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                    HKCategoryValueSleepAnalysis.asleepREM.rawValue,
                ]
                let mins = s
                    .filter { asleep.contains($0.value) }
                    .reduce(0.0) {
                        $0 + $1.endDate.timeIntervalSince($1.startDate)/60 }
                // No sleep data = Apple Watch not worn
                // Use neutral score instead of penalizing
                // Less than 60 mins = watch not worn or data artifact
                guard mins >= 60 else {
                    let neutral = 0.70 + Double.random(in: -0.05...0.05)
                    cont.resume(returning: max(0, min(1, neutral)))
                    return
                }
                let score: Double
                switch mins {
                case 0..<300:  score = 0.3
                case 300..<420: score = 0.6
                case 420..<540: score = 1.0
                default:        score = 0.7
                }
                cont.resume(returning: score)
            }
            self.store.execute(q)
        }
    }

    private func fatigueScore() async -> Double {
        guard HKHealthStore.isHealthDataAvailable() else {
            return simulated(base:0.72, variance:0.08)
        }
        let type = HKQuantityType(.heartRateVariabilitySDNN)
        let unit = HKUnit.secondUnit(with:.milli)
        // Sequential: baseline first, then recent
        guard
            let base   = await queryAvg(type:type, unit:unit, days:30, offset:1),
            let recent = await queryAvg(type:type, unit:unit, days:7,  offset:0),
            base > 0
        else {
            return simulated(base:0.72, variance:0.08)
        }
        return min(1.0, recent/base)
    }

    private func airScore() async -> Double {
        guard let aq = airQuality else {
            return simulated(base:0.75, variance:0.10)
        }
        switch aq.aqi {
        case 0...50:    return 1.0
        case 51...100:  return 0.75
        case 101...150: return 0.5
        case 151...200: return 0.25
        default:        return 0.1
        }
    }

    private func connectivityScore() -> Double {
        // Use lastNetworkValue — set immediately by NWPathMonitor
        let cached = SensorOrchestrator.shared.lastNetworkValue
        if cached != 0.5 { return cached }
        // Fall back to recent readings
        let readings = SensorOrchestrator.shared.recentReadings
            .filter { $0.sensorType == "network" && $0.value != 0.5 }
            .prefix(5).map { $0.value }
        if !readings.isEmpty {
            return readings.reduce(0,+) / Double(readings.count)
        }
        return 0.9
    }

    // MARK: - HealthKit Helpers (one at a time — no parallel queries)

    private func querySum(
        type: HKQuantityType,
        unit: HKUnit,
        days: Int,
        offset: Int = 0
    ) async -> Double? {
        let cal = Calendar.current
        let now = Date()
        let end = cal.date(byAdding:.day, value:-offset, to:now) ?? now
        let start = cal.date(byAdding:.day, value:-days, to:end) ?? now
        let pred = HKQuery.predicateForSamples(
            withStart:start, end:end, options:.strictStartDate)

        return await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(
                quantityType:type,
                quantitySamplePredicate:pred,
                options:.cumulativeSum
            ) { _,stats,_ in
                cont.resume(returning: stats?.sumQuantity()?.doubleValue(for:unit))
            }
            store.execute(q)
        }
    }

    private func queryAvg(
        type: HKQuantityType,
        unit: HKUnit,
        days: Int,
        offset: Int = 0
    ) async -> Double? {
        let cal = Calendar.current
        let now = Date()
        let end = cal.date(byAdding:.day, value:-offset, to:now) ?? now
        let start = cal.date(byAdding:.day, value:-days, to:end) ?? now
        let pred = HKQuery.predicateForSamples(
            withStart:start, end:end, options:.strictStartDate)

        return await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(
                quantityType:type,
                quantitySamplePredicate:pred,
                options:.discreteAverage
            ) { _, stats, error in
                guard error == nil else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: stats?.averageQuantity()?.doubleValue(for: unit))
            }
            store.execute(q)
        }
    }

    // MARK: - Helpers

    private func computeTrend(_ current: Double) -> WellnessTrend {
        guard let prev = weekHistory.last else { return .stable }
        let diff = current - prev.composite
        if diff > 5  { return .improving }
        if diff < -5 { return .declining }
        return .stable
    }

    private func simulated(base: Double, variance: Double) -> Double {
        min(1.0, max(0.0, base + Double.random(in:-variance...variance)))
    }

    private func aqiCategory(_ aqi: Int) -> String {
        switch aqi {
        case 0...50:    return "Good"
        case 51...100:  return "Moderate"
        case 101...150: return "Unhealthy for Sensitive Groups"
        case 151...200: return "Unhealthy"
        default:        return "Very Unhealthy"
        }
    }

    // MARK: - Timer (6 hour refresh)

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                let sixHours: UInt64 = 6 * 3600 * 1_000_000_000
                try? await Task.sleep(nanoseconds: sixHours)
                await self?.computeNow()
            }
        }
    }

    // MARK: - Persistence

    private func saveScore(_ score: WellnessScore) {
        // Save as today's score
        if let d = try? JSONEncoder().encode(score) {
            UserDefaults.standard.set(d, forKey: storageKey)
        }

        // Deduplicate by calendar day — only one entry per day
        let cal = Calendar.current
        let scoreDay = cal.startOfDay(for: score.date)

        // Remove any existing entry for today before appending
        weekHistory.removeAll {
            cal.startOfDay(for: $0.date) == scoreDay
        }

        weekHistory.append(score)

        // Sort by date ascending so chart reads left to right
        weekHistory.sort { $0.date < $1.date }

        // Keep only last 7 unique days
        if weekHistory.count > 7 {
            weekHistory = Array(weekHistory.suffix(7))
        }

        if let d = try? JSONEncoder().encode(weekHistory) {
            UserDefaults.standard.set(d, forKey: historyKey)
        }
    }

    private func loadHistory() {
        if let d = UserDefaults.standard.data(forKey: storageKey),
           let s = try? JSONDecoder().decode(WellnessScore.self, from: d) {
            todayScore = s
            lastComputedAt = s.date
        }
        if let d = UserDefaults.standard.data(forKey: historyKey),
           let h = try? JSONDecoder().decode([WellnessScore].self, from: d) {
            // Deduplicate on load in case of corruption
            let cal = Calendar.current
            var seen = Set<Date>()
            weekHistory = h
                .sorted { $0.date < $1.date }
                .filter { score in
                    let day = cal.startOfDay(for: score.date)
                    return seen.insert(day).inserted
                }
            // Keep only last 7
            if weekHistory.count > 7 {
                weekHistory = Array(weekHistory.suffix(7))
            }
        }
    }
}

// MARK: - Models

struct WellnessScore: Identifiable, Codable {
    let id: UUID
    let date: Date
    let composite: Double
    let components: WellnessComponents
    let trend: WellnessTrend

    init(date:Date, composite:Double,
         components:WellnessComponents, trend:WellnessTrend) {
        self.id = UUID()
        self.date = date
        self.composite = composite
        self.components = components
        self.trend = trend
    }

    var grade: String {
        switch composite {
        case 85...100: return "Excellent"
        case 70..<85:  return "Good"
        case 55..<70:  return "Fair"
        case 40..<55:  return "Low"
        default:       return "Poor"
        }
    }
}

struct WellnessComponents: Codable {
    let acoustic:     Double
    let activity:     Double
    let sleep:        Double
    let fatigue:      Double
    let airQuality:   Double
    let connectivity: Double

    var asArray: [(name:String, icon:String, value:Double, color:String)] {[
        ("Acoustic",     "waveform",                          acoustic,     "purple"),
        ("Activity",     "figure.walk",                       activity,     "green"),
        ("Sleep",        "bed.double.fill",                   sleep,        "blue"),
        ("Fatigue",      "heart.text.square",                 fatigue,      "red"),
        ("Air Quality",  "wind",                              airQuality,   "cyan"),
        ("Connectivity", "antenna.radiowaves.left.and.right", connectivity, "orange"),
    ]}
}

enum WellnessTrend: String, Codable {
    case improving, stable, declining
    var icon: String {
        switch self {
        case .improving: return "arrow.up.right"
        case .stable:    return "minus"
        case .declining: return "arrow.down.right"
        }
    }
}

struct AirQualityReading: Codable {
    let aqi: Int
    let category: String
    let primaryPollutant: String
    let timestamp: Date
}

struct CommunityWellnessSignal: Codable {
    let cityAverage: Double
    let neighborhoodPercentile: Int
    let topStressor: String
    let deviceCount: Int
    let weekTrend: WellnessTrend
}
