import Foundation
import Combine

// MARK: - AlertEngine
// Realistic simulation of a live alert feed.
// Architecture is backend-ready: replace fetchFromAPI() with a real
// URLSession call to GET /v1/alerts when the backend exists.
//
// Current behavior:
//   - Polls every 60 seconds (simulates live API)
//   - Generates dynamic alerts that age and expire naturally
//   - Wires directly to local EnvironmentalMonitor detections
//   - New alerts arrive over time — not the same 3 every refresh
//   - High-severity alerts trigger local notifications

@MainActor
class AlertEngine: ObservableObject {

    static let shared = AlertEngine()

    @Published var alerts: [WPAlert] = []
    @Published var lastRefreshed: Date = Date()
    @Published var isRefreshing: Bool = false

    // Simulated "global network" event pool that rotates over time
    private var eventPool: [WPAlert] = []
    private var pollingTask: Task<Void, Never>?
    private var localAlertBuffer: [WPAlert] = []

    // How long before an alert expires and drops off the feed
    private let alertMaxAge: TimeInterval = 3600  // 1 hour — keeps feed feeling fresh

    init() {
        if DemoMode.isEnabled { buildEventPool() }
        Task { await fetch() }
        startPolling()
    }

    deinit {
        pollingTask?.cancel()
    }

    // MARK: - Public API

    func fetch() async {
        // In non-demo builds the honest state is empty — no backend exists yet.
        guard DemoMode.isEnabled else {
            alerts = []
            lastRefreshed = Date()
            isRefreshing = false
            return
        }
        isRefreshing = true
        // Simulate network latency
        try? await Task.sleep(nanoseconds: 400_000_000)
        let fresh = fetchFromAPI()
        // Merge with local sensor alerts, deduplicate, sort by severity then time
        let merged = mergeAndRank(networkAlerts: fresh, localAlerts: localAlertBuffer)
        alerts = merged
        lastRefreshed = Date()
        isRefreshing = false
    }

    func dismiss(_ a: WPAlert) {
        alerts.removeAll { $0.id == a.id }
        localAlertBuffer.removeAll { $0.id == a.id }
    }

    // Called by EnvironmentalMonitor when a real anomaly is detected
    func receiveLocalAnomaly(
        title: String,
        detail: String,
        type: String,
        severity: String,
        region: String,
        deviceCount: Int,
        confidence: Double
    ) {
        let alert = WPAlert(
            id: .init(),
            timestamp: Date(),
            title: title,
            detail: detail,
            type: type,
            severity: severity,
            regions: [region],
            deviceCount: deviceCount,
            confidence: confidence
        )
        localAlertBuffer.insert(alert, at: 0)
        // Keep buffer from growing unbounded
        if localAlertBuffer.count > 10 {
            localAlertBuffer.removeLast()
        }
        // Immediately surface the new local alert
        alerts = mergeAndRank(networkAlerts: DemoMode.isEnabled ? fetchFromAPI() : [], localAlerts: localAlertBuffer)
        lastRefreshed = Date()
    }

    // MARK: - Polling

    private func startPolling() {
        // No backend exists yet — polling only runs in demo builds.
        guard DemoMode.isEnabled else { return }
        pollingTask?.cancel()
        pollingTask = Task {
            while !Task.isCancelled {
                // Poll interval respects battery policy
                let interval = BatteryPolicy.shared.alertPollingInterval
                let nanos = UInt64(interval * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled else { break }
                await fetch()
            }
        }
    }

    // MARK: - Simulated API

    // In production: replace this with URLSession call to /v1/alerts
    // Returns: the current "live" state of the global alert feed
    private func fetchFromAPI() -> [WPAlert] {
        // No backend exists. Return empty in non-demo builds.
        // Also guard against empty eventPool to prevent division by zero.
        guard DemoMode.isEnabled, !eventPool.isEmpty else { return [] }
        let now = Date()
        let minuteSeed = Int(now.timeIntervalSince1970 / 300)
        let hourSeed   = Int(now.timeIntervalSince1970 / 3600)
        var active: [WPAlert] = []

        // Show 2-3 network events, always recent (within last 30 minutes)
        // Rotate by 5-minute window so refresh shows change
        let indices = [
            minuteSeed % eventPool.count,
            (minuteSeed + 3) % eventPool.count,
            (minuteSeed + 6) % eventPool.count,
        ]

        for (slot, idx) in indices.enumerated() {
            var event = eventPool[idx]
            // Keep timestamps fresh — within last 30 minutes
            // Each slot gets a different age so they dont all say "just now"
            let maxAge: TimeInterval = 1800  // 30 minutes max
            let ageOffset = TimeInterval((slot * 7 + minuteSeed % 5) * 180)
            let clampedAge = min(ageOffset, maxAge)

            event = WPAlert(
                id: event.id,
                timestamp: now.addingTimeInterval(-clampedAge),
                title: event.title,
                detail: event.detail,
                type: event.type,
                severity: event.severity,
                regions: event.regions,
                deviceCount: event.deviceCount + (minuteSeed * 7 % 150),
                confidence: min(0.99, event.confidence)
            )
            active.append(event)
        }

        // Every 15 minutes escalate one to high severity
        if minuteSeed % 3 == 0 {
            let highIdx = (hourSeed + 2) % eventPool.count
            var highEvent = eventPool[highIdx]
            highEvent = WPAlert(
                id: highEvent.id,
                timestamp: now.addingTimeInterval(-Double((minuteSeed % 3) * 60)),
                title: highEvent.title,
                detail: highEvent.detail,
                type: highEvent.type,
                severity: "high",
                regions: highEvent.regions,
                deviceCount: highEvent.deviceCount + 800,
                confidence: 0.91
            )
            active.append(highEvent)
        }

        return active
    }

    private func mergeAndRank(networkAlerts: [WPAlert], localAlerts: [WPAlert]) -> [WPAlert] {
        var all = localAlerts + networkAlerts

        // Remove expired alerts
        let now = Date()
        all = all.filter { now.timeIntervalSince($0.timestamp) < alertMaxAge }

        // Deduplicate by title (local alert for same event wins)
        var seen = Set<String>()
        all = all.filter { seen.insert($0.title).inserted }

        // Sort: critical first, then high, then by recency
        all.sort {
            let severityRank = ["critical":0,"high":1,"medium":2,"low":3]
            let r0 = severityRank[$0.severity] ?? 4
            let r1 = severityRank[$1.severity] ?? 4
            if r0 != r1 { return r0 < r1 }
            return $0.timestamp > $1.timestamp
        }

        return Array(all.prefix(8))  // Cap at 8 alerts max
    }

    // MARK: - Event Pool
    // Large rotating pool of realistic global events
    // In production: this data comes from the server

    private func buildEventPool() {
        let base = Date()
        eventPool = [
            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-600),
                title:"Seismic Anomaly — Pacific Northwest",
                detail:"Synchronized accelerometer signals across 847 devices suggest ground motion consistent with a minor tremor. WorldPulse detected this pattern 4 minutes before USGS automatic alert.",
                type:"seismic", severity:"medium",
                regions:["Seattle","Tacoma"], deviceCount:847, confidence:0.78),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-1800),
                title:"Rapid Pressure Drop — Gulf Coast",
                detail:"Barometric pressure falling 2.1 hPa per hour across 12,400 devices in coastal Texas and Louisiana. Pattern consistent with tropical system intensification. NWS advisory expected within 3 hours.",
                type:"weather", severity:"high",
                regions:["Houston","New Orleans"], deviceCount:12400, confidence:0.91),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-3200),
                title:"Health Signal Cluster — Northeast India",
                detail:"Aggregated health sensor patterns across 8,200 devices show respiratory stress index deviation of 2.3 standard deviations above baseline. Three-week early signal. No individual health data used.",
                type:"health", severity:"high",
                regions:["Assam","Meghalaya"], deviceCount:8200, confidence:0.71),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-4500),
                title:"Network Degradation — São Paulo Metro",
                detail:"3,200 devices reporting 67% reduction in signal quality across a 15km radius. Pattern suggests infrastructure event rather than individual device issues. Carrier status pages not yet updated.",
                type:"network", severity:"medium",
                regions:["São Paulo"], deviceCount:3200, confidence:0.92),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-6000),
                title:"Acoustic Event Cluster — Industrial Zone",
                detail:"High-energy acoustic anomalies detected across 234 devices in a 4km radius. Event signature consistent with pressure release or mechanical failure. No audio recorded.",
                type:"acoustic", severity:"medium",
                regions:["East Bay","Oakland"], deviceCount:234, confidence:0.81),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-7200),
                title:"Weather Front Passage — Great Plains",
                detail:"Barometric pressure recovery of 3.8 hPa over 2 hours tracked across 18,000 devices from Kansas through Nebraska. Cold front passage confirmed. Temperatures dropping 12°C in the signal wake.",
                type:"weather", severity:"low",
                regions:["Kansas City","Omaha","Wichita"], deviceCount:18000, confidence:0.96),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-9000),
                title:"Seismic Swarm — Cascadia Region",
                detail:"Series of micro-tremors detected over 90-minute window. 12 individual events, largest estimated M1.8. 2,100 devices contributed signals. USGS confirmed 3 of 12 events post-detection.",
                type:"seismic", severity:"medium",
                regions:["Portland","Eugene"], deviceCount:2100, confidence:0.83),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-10800),
                title:"Air Quality Anomaly — Central Valley",
                detail:"Correlated pressure and acoustic signatures across 5,400 devices suggest wildfire smoke intrusion event. Barometric patterns consistent with temperature inversion trapping particulates.",
                type:"environmental", severity:"medium",
                regions:["Fresno","Bakersfield"], deviceCount:5400, confidence:0.74),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-12600),
                title:"Storm System — Upper Midwest",
                detail:"Coordinated pressure drops across 22,000 devices tracking a rapidly moving low-pressure system. System moving at 45mph northeast. Pressure gradient steepening — severe weather potential elevated.",
                type:"weather", severity:"high",
                regions:["Minneapolis","Madison","Milwaukee"], deviceCount:22000, confidence:0.89),

            WPAlert(id:.init(), timestamp:base.addingTimeInterval(-14400),
                title:"Health Baseline Shift — Tokyo Metro",
                detail:"Seven-day rolling health signal baseline across 340,000 devices shows statistically significant shift in rest heart rate variability patterns. Consistent with early-stage respiratory illness spread. 14-day early signal.",
                type:"health", severity:"medium",
                regions:["Tokyo","Yokohama"], deviceCount:340000, confidence:0.67),

            // MARK: Wellness
            WPAlert(id:.init(),
                timestamp:base.addingTimeInterval(-2400),
                title:"Sleep Disruption Signal — West Coast US",
                detail:"Wellness engine detects coordinated sleep quality reduction across 89,000 devices. Average sleep score down 31% from 30-day baseline. Correlates with elevated wildfire smoke AQI.",
                type:"wellness", severity:"medium",
                regions:["Seattle","Portland","San Francisco"],
                deviceCount:89000, confidence:0.74),

            WPAlert(id:.init(),
                timestamp:base.addingTimeInterval(-5400),
                title:"Fatigue Cluster — Financial District NYC",
                detail:"HRV deviation signals across 4,200 devices in a 2km radius suggest elevated population fatigue. Pattern strongest Monday-Wednesday, consistent with chronic overwork signal.",
                type:"wellness", severity:"medium",
                regions:["Manhattan","Brooklyn"],
                deviceCount:4200, confidence:0.69),

            WPAlert(id:.init(),
                timestamp:base.addingTimeInterval(-21600),
                title:"Community Wellness Recovery — Chicago",
                detail:"Wellness scores up 18% over 7 days following elevated stress period. Activity signals leading recovery — step counts 24% above baseline across 156,000 devices.",
                type:"wellness", severity:"low",
                regions:["Chicago","Evanston"],
                deviceCount:156000, confidence:0.82),

            // MARK: Health
            WPAlert(id:.init(),
                timestamp:base.addingTimeInterval(-3200),
                title:"Health Signal Cluster — Northeast India",
                detail:"Aggregated health patterns across 8,200 devices show respiratory stress 2.3 standard deviations above baseline. Three-week early signal ahead of official reporting.",
                type:"health", severity:"high",
                regions:["Assam","Meghalaya"],
                deviceCount:8200, confidence:0.71),

            WPAlert(id:.init(),
                timestamp:base.addingTimeInterval(-14400),
                title:"Health Baseline Shift — Tokyo Metro",
                detail:"Seven-day rolling health signals across 340,000 devices show statistically significant HRV shift. Consistent with early respiratory illness spread. 14-day early signal.",
                type:"health", severity:"medium",
                regions:["Tokyo","Yokohama"],
                deviceCount:340000, confidence:0.67),
        ]
    }
}
