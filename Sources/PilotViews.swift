import SwiftUI
import Charts

// MARK: - Shared styling

private let pilotBackground = Color(red: 0.05, green: 0.07, blue: 0.15)

private struct PilotCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private func formatChange(_ hPa: Double) -> String {
    String(format: "%+.2f hPa", hPa)
}

private func formatDuration(since date: Date, now: Date) -> String {
    let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
    if minutes < 60 { return "\(minutes) min" }
    return "\(minutes / 60) h \(minutes % 60) min"
}

/// Plain-language trend from a pressure change over `hours`. Descriptive
/// only: no forecast is implied.
func describePressureTrend(deltaHPa: Double, hours: Int) -> String {
    let rate3h = deltaHPa * 3.0 / Double(max(hours, 1))   // normalise to 3 h
    let size = String(format: "%.1f hPa", abs(deltaHPa))
    let span = hours == 1 ? "the last hour" : "the last \(hours) hours"
    if abs(rate3h) < 0.5 { return "Steady: changed \(size) over \(span)." }
    let direction = deltaHPa < 0 ? "Falling" : "Rising"
    let speed = abs(rate3h) >= 3.0 ? " quickly" : ""
    return "\(direction)\(speed): \(size) over \(span)."
}

// MARK: - Now tab

struct NowView: View {
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var mon: EnvironmentalMonitor
    @ObservedObject private var tendency = PressureTendencyEngine.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(PilotConfig.statusLine)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.6))

                    statusCard
                    stillnessCard
                    changeCard

                    Text("Pressure changes are only measured while your phone sits still, because moving a phone (stairs, a car, another room) changes the pressure it reads. Phones are still most of the night, so most measurements happen then. You don't need to do anything.")
                        .font(.footnote)
                        .foregroundColor(.white.opacity(0.5))
                        .padding(.horizontal, 4)
                }
                .padding(16)
            }
            .background(pilotBackground.ignoresSafeArea())
            .navigationTitle("Now")
        }
        .navigationViewStyle(.stack)
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { t in
            if scenePhase == .active { now = t }
        }
    }

    private var isMeasuring: Bool {
        so.currentCell != nil && so.activeSensors.contains("barometric")
    }

    private var statusCard: some View {
        PilotCard {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .fill(isMeasuring ? Color.green : Color.orange)
                    .frame(width: 12, height: 12)
                    .padding(.top, 6)
                VStack(alignment: .leading, spacing: 6) {
                    Text(isMeasuring ? "Measuring" : "Waiting for location")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Text(isMeasuring
                         ? "Air pressure is recorded once a minute, including while your phone is locked."
                         : "Approximate location is needed to place readings in a 5 km grid cell. Check Location in Settings.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.7))
                    Text("\(so.storedReadingCount) readings saved on this phone")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                }
            }
        }
    }

    private var stillnessCard: some View {
        PilotCard {
            VStack(alignment: .leading, spacing: 6) {
                Label("Phone stillness", systemImage: "iphone")
                    .font(.headline)
                    .foregroundColor(.white)
                if let since = mon.stillSince {
                    Text("Still for \(formatDuration(since: since, now: now))")
                        .font(.title3.bold())
                        .foregroundColor(.cyan)
                    Text("A 1-hour pressure change is recorded after about an hour of stillness.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                } else {
                    Text("Moving")
                        .font(.title3.bold())
                        .foregroundColor(.orange)
                    Text("Pressure is still recorded; pressure changes resume once the phone is still.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                }
            }
        }
    }

    private var changeCard: some View {
        PilotCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Latest pressure change", systemImage: "chart.line.downtrend.xyaxis")
                    .font(.headline)
                    .foregroundColor(.white)
                if tendency.latest1h == nil && tendency.latest3h == nil {
                    Text("None yet. The first one appears after about an hour of the phone sitting still.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.7))
                } else {
                    if let o = tendency.latest1h { changeRow("1-hour change", o) }
                    if let o = tendency.latest3h { changeRow("3-hour change", o) }
                }
                Text("\(tendency.todayCount) pressure-change observations today")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }
        }
        .task { tendency.restoreIfNeeded() }
    }

    private func changeRow(_ label: String, _ o: TendencyObservation) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundColor(.white)
                Text("as of \(o.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(formatChange(o.deltaHPa))
                    .font(.title3.monospacedDigit().bold())
                    .foregroundColor(.cyan)
                Text(String(format: "± %.2f", o.uncertaintyHPa))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.5))
            }
        }
    }
}

// MARK: - Pressure tab

struct PressurePoint: Identifiable {
    let id = UUID()
    let time: Date
    let hPa: Double
}

struct PressureView: View {
    @EnvironmentObject var mon: EnvironmentalMonitor
    @ObservedObject private var tendency = PressureTendencyEngine.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var points: [PressurePoint] = []

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    currentCard
                    trendCard
                    chartCard
                }
                .padding(16)
            }
            .background(pilotBackground.ignoresSafeArea())
            .navigationTitle("Pressure")
        }
        .navigationViewStyle(.stack)
        .task { await load() }
        .onReceive(Timer.publish(every: 300, on: .main, in: .common).autoconnect()) { _ in
            if scenePhase == .active { Task { await load() } }
        }
    }

    private var currentCard: some View {
        PilotCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sea-level pressure")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.6))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.1f", mon.currentPressure))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("hPa").foregroundColor(.white.opacity(0.6))
                    Text(String(format: "· %.2f inHg", mon.currentPressure / 33.8639))
                        .foregroundColor(.white.opacity(0.6))
                }
                Text(String(format: "Station pressure %.1f hPa (not adjusted for altitude)", mon.stationPressure))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }
        }
    }

    private var trendCard: some View {
        PilotCard {
            VStack(alignment: .leading, spacing: 6) {
                Label("Trend", systemImage: "arrow.up.and.down")
                    .font(.headline)
                    .foregroundColor(.white)
                if let o = latestTrend {
                    let ageH = Date().timeIntervalSince(o.end) / 3600
                    if ageH <= 3 {
                        Text(describePressureTrend(deltaHPa: o.deltaHPa, hours: o.windowHours))
                            .font(.title3)
                            .foregroundColor(.cyan)
                        Text("Measured while your phone was still, as of \(o.end.formatted(date: .omitted, time: .shortened)).")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.5))
                    } else {
                        Text("Last measured \(o.end.formatted(date: .omitted, time: .shortened)) (\(Int(ageH)) h ago)")
                            .font(.subheadline.bold())
                            .foregroundColor(.white.opacity(0.7))
                        Text(describePressureTrend(deltaHPa: o.deltaHPa, hours: o.windowHours))
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.6))
                        Text("Trends are measured only after about an hour with the phone still, such as on a desk or overnight, so walking and driving don't distort them.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.5))
                    }
                } else {
                    Text("No still hour in the last 24 hours.")
                        .foregroundColor(.white.opacity(0.7))
                    Text("Leave the phone still for about an hour, such as on a desk or nightstand, to measure a trend. Pressure readings continue either way.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                }
            }
        }
        .task { tendency.restoreIfNeeded() }
    }

    /// Newest of the 1 h / 3 h observations, preferring 3 h when both end at the same hour.
    private var latestTrend: TendencyObservation? {
        switch (tendency.latest1h, tendency.latest3h) {
        case let (a?, b?): return a.end > b.end ? a : b
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }

    private var chartCard: some View {
        PilotCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Last 24 hours")
                    .font(.headline)
                    .foregroundColor(.white)
                if points.count < 2 {
                    Text("The graph fills in as readings are saved.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.6))
                        .frame(height: 200)
                } else {
                    let lo = (points.map(\.hPa).min() ?? 1000) - 0.5
                    let hi = (points.map(\.hPa).max() ?? 1020) + 0.5
                    Chart(points) { p in
                        LineMark(x: .value("Time", p.time), y: .value("hPa", p.hPa))
                            .foregroundStyle(Color.cyan)
                    }
                    .chartYScale(domain: lo...hi)
                    .frame(height: 220)
                }
                Text("Sea-level pressure from this phone, one reading per minute.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.5))
            }
        }
    }

    private func load() async {
        let since = Date().addingTimeInterval(-24 * 3600)
        let readings = await ReadingStore.shared.readings(sensorType: "barometric", since: since)
        let pts = readings
            .sorted { $0.timestamp < $1.timestamp }
            .map { r in
                PressurePoint(time: r.timestamp,
                              hPa: r.seaLevelPressureHPa > 0 ? r.seaLevelPressureHPa : r.value * 1100)
            }
        points = pts
    }
}

/// The pilot's region label (shown in the app and onboarding).
/// No device count: only phones running the current build count, and that
/// number changes — keep it out of the UI.
enum PilotConfig {
    static let regionLabel = "Palo Alto, CA"
    static let statusLine = "Research pilot · \(regionLabel)"
}
