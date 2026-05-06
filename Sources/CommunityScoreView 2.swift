// CommunityScoreView.swift
// WorldPulse — City and Community Score Layer
//
// DESIGN: Requirement #4 from the scoring redesign:
//   "Tokyo contributed 847,000 signals this week — you are part of that."
//   Community scores create civic pride without individual competition.
//   No leaderboard of individuals. No ranking of people. Only cities.
//   Users feel belonging to something larger, never measured against each other.

import SwiftUI
import CoreLocation

// MARK: - Community Signal Data Models

struct CitySignal: Identifiable, Codable {
    let id: UUID
    let cityName: String
    let countryCode: String
    let flag: String
    let weeklySignals: Int
    let monthlySignals: Int
    let activeDevices: Int
    let topEventType: String
    let topEventIcon: String
    let signalTrend: SignalTrend
    let isUserCity: Bool

    enum SignalTrend: String, Codable {
        case rising   = "rising"
        case stable   = "stable"
        case falling  = "falling"

        var icon: String {
            switch self {
            case .rising:  return "arrow.up.right"
            case .stable:  return "arrow.right"
            case .falling: return "arrow.down.right"
            }
        }
        var color: String {
            switch self {
            case .rising:  return "green"
            case .stable:  return "blue"
            case .falling: return "orange"
            }
        }
    }

    var formattedWeekly: String {
        if weeklySignals >= 1_000_000 {
            return String(format: "%.1fM", Double(weeklySignals) / 1_000_000)
        } else if weeklySignals >= 1_000 {
            return String(format: "%.0fK", Double(weeklySignals) / 1_000)
        }
        return "\(weeklySignals)"
    }

    var formattedDevices: String {
        if activeDevices >= 1_000 {
            return String(format: "%.0fK", Double(activeDevices) / 1_000)
        }
        return "\(activeDevices)"
    }
}

struct GridCellRanking: Identifiable {
    let id = UUID()
    let rank: Int
    let gridCell: GridCell
    let neighborhoodLabel: String
    let weeklySignals: Int
    let percentileRank: Int   // 0-100 — how this cell ranks vs all cells globally
    let isUserCell: Bool

    var formattedSignals: String {
        if weeklySignals >= 1_000 {
            return String(format: "%.0fK", Double(weeklySignals) / 1_000)
        }
        return "\(weeklySignals)"
    }
}

// MARK: - Community Score Manager

@MainActor
class CommunityScoreManager: ObservableObject {

    static let shared = CommunityScoreManager()

    @Published var cityRankings: [CitySignal] = []
    @Published var gridCellRankings: [GridCellRanking] = []
    @Published var userCitySignal: CitySignal?
    @Published var userGridPercentile: Int = 0
    @Published var globalWeeklyTotal: Int = 0
    @Published var isLoading: Bool = false

    init() {
        loadMockData()
    }

    // In production: fetch from WorldPulse API
    // GET /v1/community/cities?week=current
    // GET /v1/community/grid-cell/{lat}/{lon}/ranking
    func refresh() async {
        isLoading = true
        try? await Task.sleep(nanoseconds: 500_000_000)
        loadMockData()
        isLoading = false
    }

    func updateUserGridCell(_ cell: GridCell) {
        // Called when SensorOrchestrator gets a new location
        // In production: fetches this cell's ranking from the API
        let mockPercentile = Int.random(in: 65...95)
        userGridPercentile = mockPercentile
    }

    private func loadMockData() {
        globalWeeklyTotal = 847_293_041

        cityRankings = [
            CitySignal(id: .init(), cityName: "Tokyo", countryCode: "JP", flag: "JP",
                weeklySignals: 12_847_000, monthlySignals: 51_200_000,
                activeDevices: 284_000, topEventType: "Seismic activity",
                topEventIcon: "waveform.path", signalTrend: .rising, isUserCity: false),
            CitySignal(id: .init(), cityName: "New York", countryCode: "US", flag: "US",
                weeklySignals: 9_234_000, monthlySignals: 38_100_000,
                activeDevices: 198_000, topEventType: "Weather fronts",
                topEventIcon: "cloud.bolt", signalTrend: .stable, isUserCity: false),
            CitySignal(id: .init(), cityName: "London", countryCode: "GB", flag: "GB",
                weeklySignals: 7_891_000, monthlySignals: 31_400_000,
                activeDevices: 167_000, topEventType: "Pressure systems",
                topEventIcon: "barometer", signalTrend: .rising, isUserCity: false),
            CitySignal(id: .init(), cityName: "Seoul", countryCode: "KR", flag: "KR",
                weeklySignals: 6_543_000, monthlySignals: 26_100_000,
                activeDevices: 143_000, topEventType: "Air quality signals",
                topEventIcon: "wind", signalTrend: .stable, isUserCity: false),
            CitySignal(id: .init(), cityName: "Sao Paulo", countryCode: "BR", flag: "BR",
                weeklySignals: 5_218_000, monthlySignals: 20_800_000,
                activeDevices: 112_000, topEventType: "Storm systems",
                topEventIcon: "hurricane", signalTrend: .rising, isUserCity: false),
            CitySignal(id: .init(), cityName: "Los Angeles", countryCode: "US", flag: "US",
                weeklySignals: 4_891_000, monthlySignals: 19_500_000,
                activeDevices: 104_000, topEventType: "Seismic activity",
                topEventIcon: "waveform.path", signalTrend: .falling, isUserCity: false),
            CitySignal(id: .init(), cityName: "Mumbai", countryCode: "IN", flag: "IN",
                weeklySignals: 4_234_000, monthlySignals: 16_900_000,
                activeDevices: 89_000, topEventType: "Monsoon pressure",
                topEventIcon: "cloud.rain", signalTrend: .rising, isUserCity: false),
            CitySignal(id: .init(), cityName: "Istanbul", countryCode: "TR", flag: "TR",
                weeklySignals: 3_918_000, monthlySignals: 15_600_000,
                activeDevices: 84_000, topEventType: "Seismic monitoring",
                topEventIcon: "waveform.path.ecg", signalTrend: .stable, isUserCity: false),
            CitySignal(id: .init(), cityName: "Your City", countryCode: "US", flag: "US",
                weeklySignals: 847_000, monthlySignals: 3_388_000,
                activeDevices: 18_400, topEventType: "Mixed signals",
                topEventIcon: "globe", signalTrend: .rising, isUserCity: true),
            CitySignal(id: .init(), cityName: "Paris", countryCode: "FR", flag: "FR",
                weeklySignals: 3_421_000, monthlySignals: 13_600_000,
                activeDevices: 74_000, topEventType: "Weather fronts",
                topEventIcon: "cloud.bolt", signalTrend: .stable, isUserCity: false),
        ]

        userCitySignal = cityRankings.first(where: { $0.isUserCity })

        gridCellRankings = [
            GridCellRanking(rank: 1,  gridCell: GridCell(.init(latitude: 37.785, longitude: -122.406)),
                neighborhoodLabel: "Downtown Core",          weeklySignals: 12_840, percentileRank: 99, isUserCell: false),
            GridCellRanking(rank: 2,  gridCell: GridCell(.init(latitude: 37.740, longitude: -122.420)),
                neighborhoodLabel: "Mission District",       weeklySignals: 9_234,  percentileRank: 97, isUserCell: false),
            GridCellRanking(rank: 3,  gridCell: GridCell(.init(latitude: 37.800, longitude: -122.415)),
                neighborhoodLabel: "North Waterfront",       weeklySignals: 8_100,  percentileRank: 95, isUserCell: false),
            GridCellRanking(rank: 4,  gridCell: GridCell(.init(latitude: 37.760, longitude: -122.430)),
                neighborhoodLabel: "Your Neighborhood",      weeklySignals: 4_218,  percentileRank: 82, isUserCell: true),
            GridCellRanking(rank: 5,  gridCell: GridCell(.init(latitude: 37.770, longitude: -122.440)),
                neighborhoodLabel: "Western District",       weeklySignals: 3_891,  percentileRank: 78, isUserCell: false),
        ]

        userGridPercentile = 82
    }
}

// MARK: - Community Score View

struct CommunityScoreView: View {

    @StateObject private var communityManager = CommunityScoreManager.shared
    @EnvironmentObject var sensorOrchestrator: SensorOrchestrator
    @State private var selectedScope: CommunityScope = .city

    enum CommunityScope: String, CaseIterable {
        case city         = "Cities"
        case neighborhood = "Near You"
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        globalPulseCard
                        yourCityCard
                        scopePicker
                        if selectedScope == .city {
                            cityRankingsList
                        } else {
                            neighborhoodRankings
                        }
                    }
                    .padding(.vertical, 16)
                }
                .refreshable { await communityManager.refresh() }
            }
            .navigationTitle("Community")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                if let cell = sensorOrchestrator.currentCell {
                    communityManager.updateUserGridCell(cell)
                }
            }
        }
    }

    // MARK: - Global Pulse Card

    private var globalPulseCard: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.18, blue: 0.40),
                         Color(red: 0.02, green: 0.08, blue: 0.25)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))

            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("GLOBAL NETWORK")
                            .font(.caption.bold())
                            .foregroundColor(.cyan.opacity(0.8))
                            .kerning(1.2)
                        Text("This Week")
                            .font(.headline)
                            .foregroundColor(.white)
                    }
                    Spacer()
                    LiveIndicator()
                }

                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(formatBigNumber(communityManager.globalWeeklyTotal))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("signals")
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.6))
                }

                HStack(spacing: 16) {
                    GlobalStat(label: "Active Cities", value: "\(communityManager.cityRankings.count)+")
                    GlobalStat(label: "Active Devices", value: "1.5B")
                    GlobalStat(label: "Avg per Device", value: "564")
                }

                Text("You are part of this.")
                    .font(.subheadline)
                    .foregroundColor(.cyan.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(24)
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Your City Card

    private var yourCityCard: some View {
        Group {
            if let city = communityManager.userCitySignal {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("YOUR CITY")
                                .font(.caption.bold())
                                .foregroundColor(.cyan)
                                .kerning(1.0)
                            Text(city.cityName)
                                .font(.title2.bold())
                                .foregroundColor(.white)
                        }
                        Spacer()
                        TrendBadge(trend: city.signalTrend)
                    }

                    HStack(spacing: 0) {
                        CityStat(label: "This Week",   value: city.formattedWeekly,  color: .cyan)
                        Divider().background(Color.white.opacity(0.1)).frame(height: 40)
                        CityStat(label: "Active Devices", value: city.formattedDevices, color: .blue)
                        Divider().background(Color.white.opacity(0.1)).frame(height: 40)
                        CityStat(label: "Your %ile",  value: "Top \(100 - communityManager.userGridPercentile)%", color: .green)
                    }
                    .background(Color.white.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        Image(systemName: city.topEventIcon)
                            .font(.caption)
                            .foregroundColor(.cyan)
                        Text("Top signal type this week: \(city.topEventType)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                .padding(18)
                .background(Color.cyan.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cyan.opacity(0.3), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Scope Picker

    private var scopePicker: some View {
        Picker("", selection: $selectedScope) {
            ForEach(CommunityScope.allCases, id: \.self) { scope in
                Text(scope.rawValue).tag(scope)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
    }

    // MARK: - City Rankings

    private var cityRankingsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Global City Rankings")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                Text("This week")
                    .font(.caption).foregroundColor(.white.opacity(0.4))
            }
            .padding(.horizontal, 16)

            Text("Cities, not individuals. No one is ranked against you.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.4))
                .padding(.horizontal, 16)

            ForEach(Array(communityManager.cityRankings
                .sorted { $0.weeklySignals > $1.weeklySignals }
                .enumerated()), id: \.offset) { index, city in
                CityRankingRow(city: city, rank: index + 1,
                    maxSignals: communityManager.cityRankings.map(\.weeklySignals).max() ?? 1)
            }
        }
    }

    // MARK: - Neighborhood Rankings

    private var neighborhoodRankings: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Neighborhoods Near You")
                    .font(.headline).foregroundColor(.white)
                Text("Your grid cell (±5km) compared to nearby areas. Exact locations never shown.")
                    .font(.caption).foregroundColor(.white.opacity(0.4))
            }
            .padding(.horizontal, 16)

            // User's percentile highlight
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "location.fill")
                        .foregroundColor(.cyan).font(.subheadline)
                    Text("Your neighborhood is in the")
                        .font(.subheadline).foregroundColor(.white.opacity(0.7))
                    Text("top \(100 - communityManager.userGridPercentile)%")
                        .font(.subheadline.bold()).foregroundColor(.cyan)
                    Spacer()
                }
                Text("of all active grid cells globally this week.")
                    .font(.caption).foregroundColor(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(Color.cyan.opacity(0.07))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.25), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)

            ForEach(communityManager.gridCellRankings) { cell in
                NeighborhoodRow(cell: cell)
            }
        }
    }

    private func formatBigNumber(_ n: Int) -> String {
        if n >= 1_000_000_000 {
            return String(format: "%.1fB", Double(n) / 1_000_000_000)
        } else if n >= 1_000_000 {
            return String(format: "%.1fM", Double(n) / 1_000_000)
        } else if n >= 1_000 {
            return String(format: "%.0fK", Double(n) / 1_000)
        }
        return "\(n)"
    }
}

// MARK: - Supporting Views

struct LiveIndicator: View {
    @State private var pulsing = false
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
                .scaleEffect(pulsing ? 1.4 : 1.0)
                .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: pulsing)
                .onAppear { pulsing = true }
            Text("LIVE")
                .font(.caption.bold())
                .foregroundColor(.green)
                .kerning(1.0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.green.opacity(0.12))
        .clipShape(Capsule())
    }
}

struct GlobalStat: View {
    let label: String; let value: String
    var body: some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(.white)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.5))
        }.frame(maxWidth: .infinity)
    }
}

struct CityStat: View {
    let label: String; let value: String; let color: Color
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.5))
        }.frame(maxWidth: .infinity).padding(.vertical, 10)
    }
}

struct TrendBadge: View {
    let trend: CitySignal.SignalTrend
    var color: Color { trend == .rising ? .green : trend == .stable ? .blue : .orange }
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: trend.icon).font(.caption2)
            Text(trend.rawValue.capitalized).font(.caption.bold())
        }
        .foregroundColor(color)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }
}

struct CityRankingRow: View {
    let city: CitySignal
    let rank: Int
    let maxSignals: Int

    var barWidth: Double {
        Double(city.weeklySignals) / Double(max(maxSignals, 1))
    }
    var rankColor: Color {
        city.isUserCity ? .cyan : rank <= 3 ? .yellow : .white.opacity(0.5)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Text("\(rank)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(rankColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(city.cityName)
                            .font(.subheadline.bold())
                            .foregroundColor(city.isUserCity ? .cyan : .white)
                        if city.isUserCity {
                            Text("YOU")
                                .font(.caption2.bold())
                                .foregroundColor(.black)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.cyan)
                                .clipShape(Capsule())
                        }
                    }
                    HStack(spacing: 6) {
                        Image(systemName: city.topEventIcon)
                            .font(.caption2).foregroundColor(.white.opacity(0.4))
                        Text(city.topEventType)
                            .font(.caption2).foregroundColor(.white.opacity(0.4))
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(city.formattedWeekly)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(city.isUserCity ? .cyan : .white)
                    TrendBadge(trend: city.signalTrend)
                }
            }

            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.08)).frame(height: 4)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(city.isUserCity ? Color.cyan : Color.white.opacity(0.3))
                        .frame(width: g.size.width * barWidth, height: 4)
                }
            }.frame(height: 4)
        }
        .padding(14)
        .background(city.isUserCity ? Color.cyan.opacity(0.06) : Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(city.isUserCity ? Color.cyan.opacity(0.3) : Color.white.opacity(0.06), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }
}

struct NeighborhoodRow: View {
    let cell: GridCellRanking
    var body: some View {
        HStack(spacing: 14) {
            Text("#\(cell.rank)")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(cell.isUserCell ? .cyan : .white.opacity(0.4))
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(cell.neighborhoodLabel)
                    .font(.subheadline.bold())
                    .foregroundColor(cell.isUserCell ? .cyan : .white)
                Text("Top \(100 - cell.percentileRank)% globally")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(cell.formattedSignals)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(cell.isUserCell ? .cyan : .white)
                Text("this week")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }

            if cell.isUserCell {
                Image(systemName: "location.fill")
                    .font(.caption).foregroundColor(.cyan)
            }
        }
        .padding(14)
        .background(cell.isUserCell ? Color.cyan.opacity(0.06) : Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(cell.isUserCell ? Color.cyan.opacity(0.3) : Color.white.opacity(0.06), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }
}