// CommunityScoreView.swift
// WorldPulse — City and Community Score Layer
//
// DESIGN: Requirement #4 from the scoring redesign:
//   "Tokyo contributed 847,000 signals this week — you are part of that."
//   Community scores create civic pride without individual competition.
//   No leaderboard of individuals. No ranking of people. Only cities.
//   Users feel belonging to something larger, never measured against each other.

import SwiftUI
import Combine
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

// MARK: - Location Helper

class LocationHelper: NSObject, CLLocationManagerDelegate {
    static let shared = LocationHelper()
    private let lm = CLLocationManager()
    private var completion: ((CLLocation?) -> Void)?

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestOneTimeLocation() async -> CLLocation? {
        await withCheckedContinuation { cont in
            completion = { loc in cont.resume(returning: loc) }
            lm.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        completion?(locations.last)
        completion = nil
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        completion?(nil)
        completion = nil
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
    @Published var userCityName: String = "Your City"
    @Published var userLocalReadings: Int = 0

    private let geocoder = CLGeocoder()
    private var lastGeocodedLocation: CLLocation?

    init() {
        loadMockData()
        Task { await refreshLiveData() }
    }

    // ── Live data refresh ──
            func refreshLiveData() async {
        isLoading = true

        // Step 1: Get real local reading count
        userLocalReadings = localReadingCount()

        // Step 2: Use currentCell from SensorOrchestrator for location
        // This works immediately without waiting for significant location change
        // Get accurate location for geocoding
        // Try: 1) stored GPS, 2) one-time request, 3) grid cell, 4) default
        let location: CLLocation?
        if let realLoc = SensorOrchestrator.shared.lastLocation {
            location = realLoc
        } else if let oneLoc = await LocationHelper.shared.requestOneTimeLocation() {
            SensorOrchestrator.shared.lastLocation = oneLoc
            location = oneLoc
        } else if let cell = SensorOrchestrator.shared.currentCell {
            let lat = Double(cell.lat) * 0.045 + 0.0225
            let lon = Double(cell.lon) * 0.045 + 0.0225
            location = CLLocation(latitude: lat, longitude: lon)
        } else {
            location = nil   // no location yet — don't pretend to be in San Jose
        }

        if let location {
            await reverseGeocode(location)
            updateNearbyGridCells(from: location)
        }

        // Step 3: Update user city with real data
        updateUserCity()

        isLoading = false
    }

    
    private func reverseGeocode(_ location: CLLocation) async {
        // Skip if we already geocoded this location recently
        if let last = lastGeocodedLocation,
           last.distance(from: location) < 1000 { return }

        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            if let placemark = placemarks.first {
                let city = placemark.locality
                    ?? placemark.subAdministrativeArea
                    ?? placemark.administrativeArea
                    ?? "Your City"
                userCityName = city
                lastGeocodedLocation = location
            }
        } catch {
            // Keep existing city name on error
        }
    }

    private func updateUserCity() {
        // Real counts only: readings stored on this device. (Previously the
        // total was multiplied by 7 and 30 to "extrapolate" weekly/monthly.)

        let userCity = CitySignal(
            id: .init(),
            cityName: userCityName,
            countryCode: "US",
            flag: "🇺🇸",
            weeklySignals: userLocalReadings,
            monthlySignals: userLocalReadings,
            activeDevices: 1, // just you for now
            topEventType: "Environmental monitoring",
            topEventIcon: "sensor.tag.radiowaves.forward",
            signalTrend: userLocalReadings > 50 ? .rising : .stable,
            isUserCity: true
        )
        userCitySignal = userCity

        // Insert user city at top of rankings
        cityRankings = cityRankings.filter { !$0.isUserCity }
        cityRankings.insert(userCity, at: 0)
        globalWeeklyTotal = cityRankings.reduce(0) { $0 + $1.weeklySignals }
    }

    private     func updateNearbyGridCells(from location: CLLocation) {
        let baseLat = location.coordinate.latitude
        let baseLon = location.coordinate.longitude

        // Generate nearby grid cells (5km grid)
        let allOffsets: [(Double, Double)] = [
            (0, 0),
            (0.045, 0),
            (-0.045, 0),
            (0, 0.065),
            (0, -0.065),
            (0.045, 0.065),
            (-0.045, -0.065),
        ]

        // Without a live backend there is no data for neighboring cells, so
        // non-demo builds show only the user's own cell. Demo builds keep the
        // illustrative neighbors (Debug / WORLDPULSE_DEMO builds only).
        let offsets = DemoMode.isEnabled ? allOffsets : [allOffsets[0]]

        // Build initial rankings with coordinates
        let rankings: [GridCellRanking] = offsets.enumerated().map { i, offset in
            let cell = GridCell(.init(
                latitude: baseLat + offset.0,
                longitude: baseLon + offset.1))
            let isUser = i == 0
            let signals = isUser ? userLocalReadings : Int(Double(userLocalReadings) * Double.random(in:0.3...1.5))
            let percentile = isUser
                ? min(99, userLocalReadings / 2)
                : min(100, Int(Double(userLocalReadings) * Double.random(in:0.2...0.8)))
            return GridCellRanking(
                rank: i + 1, gridCell: cell,
                neighborhoodLabel: isUser ? "Your Location" : "Nearby",
                weeklySignals: signals,
                percentileRank: percentile,
                isUserCell: isUser)
        }

        gridCellRankings = rankings
                .sorted { $0.weeklySignals > $1.weeklySignals }
                .enumerated()
                .map { i, r in GridCellRanking(
                    rank: i+1, gridCell: r.gridCell,
                    neighborhoodLabel: r.neighborhoodLabel,
                    weeklySignals: r.weeklySignals,
                    percentileRank: r.percentileRank,
                    isUserCell: r.isUserCell) }

        // Geocode each cell asynchronously
        Task {
            let geocoder = CLGeocoder()
            for i in 0..<offsets.count {
                let lat = baseLat + offsets[i].0
                let lon = baseLon + offsets[i].1
                let loc = CLLocation(latitude: lat, longitude: lon)
                if let placemark = try? await geocoder
                    .reverseGeocodeLocation(loc).first {
                    var name = placemark.locality
                        ?? placemark.subAdministrativeArea
                        ?? placemark.name
                        ?? "Nearby"
                    // User cell always shows Your Location
                    if i == 0 {
                        name = "Your Location"
                    } else {
                        // Avoid duplicating user city name
                        let existingNames = self.gridCellRankings.map { $0.neighborhoodLabel }
                        if existingNames.contains(name) {
                            // Add compass direction to disambiguate
                            let dirs = ["","N","S","E","W","NE","SW"]
                            let dir = i < dirs.count ? dirs[i] : ""
                            name = "\(name) \(dir)".trimmingCharacters(in:.whitespaces)
                        }
                    }
                    if i < self.gridCellRankings.count {
                        let old = self.gridCellRankings[i]
                        self.gridCellRankings[i] = GridCellRanking(
                            rank: old.rank,
                            gridCell: old.gridCell,
                            neighborhoodLabel: name,
                            weeklySignals: old.weeklySignals,
                            percentileRank: old.percentileRank,
                            isUserCell: old.isUserCell)
                    }
                }
                // Rate limit geocoding — Apple allows 50 req/min
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    
    private func localReadingCount() -> Int {
        guard let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first else { return 0 }
        let dataDir = docs.appendingPathComponent("WorldPulse_Data")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dataDir, includingPropertiesForKeys: nil) else { return 0 }
        var total = 0
        for file in files where file.pathExtension == "jsonl" {
            if let text = try? String(contentsOf: file, encoding: .utf8) {
                total += text.components(separatedBy: "\n")
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    .count
            }
        }
        return total
    }

    // Called by pull-to-refresh
    func refresh() async {
        await refreshLiveData()
    }

    // Called when grid cell updates
    func updateUserGridCell(_ cell: GridCell) {
        if let loc = SensorOrchestrator.shared.lastLocation {
            updateNearbyGridCells(from: loc)
        }
    }

    // Mock data for global city rankings
    func loadMockData() {
        guard DemoMode.isEnabled else { return }
        cityRankings = [
            CitySignal(id:.init(), cityName:"Tokyo", countryCode:"JP",
                flag:"🇯🇵", weeklySignals:847000, monthlySignals:3200000,
                activeDevices:42000, topEventType:"Seismic monitoring",
                topEventIcon:"waveform.path.ecg", signalTrend:.rising,
                isUserCity:false),
            CitySignal(id:.init(), cityName:"São Paulo", countryCode:"BR",
                flag:"🇧🇷", weeklySignals:623000, monthlySignals:2400000,
                activeDevices:31000, topEventType:"Weather tracking",
                topEventIcon:"cloud.bolt.rain", signalTrend:.stable,
                isUserCity:false),
            CitySignal(id:.init(), cityName:"Mumbai", countryCode:"IN",
                flag:"🇮🇳", weeklySignals:589000, monthlySignals:2100000,
                activeDevices:28000, topEventType:"Health signals",
                topEventIcon:"heart.text.square", signalTrend:.rising,
                isUserCity:false),
            CitySignal(id:.init(), cityName:"New York", countryCode:"US",
                flag:"🇺🇸", weeklySignals:412000, monthlySignals:1600000,
                activeDevices:21000, topEventType:"Network monitoring",
                topEventIcon:"antenna.radiowaves.left.and.right",
                signalTrend:.stable, isUserCity:false),
            CitySignal(id:.init(), cityName:"London", countryCode:"GB",
                flag:"🇬🇧", weeklySignals:387000, monthlySignals:1500000,
                activeDevices:19000, topEventType:"Environmental",
                topEventIcon:"leaf", signalTrend:.falling, isUserCity:false),
        ]
        globalWeeklyTotal = cityRankings.reduce(0) { $0 + $1.weeklySignals }
    }

} // end CommunityScoreManager

// MARK: - Community Score View

struct CommunityScoreView: View {

    @ObservedObject private var communityManager = CommunityScoreManager.shared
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
            .navigationTitle("Cities")
            .onAppear {
                Task { await CommunityScoreManager.shared.refreshLiveData() }
            }
            .onReceive(Timer.publish(every:60, on:.main, in:.common)
                .autoconnect()) { _ in
                Task {
                    await CommunityScoreManager.shared.refreshLiveData()
                }
            }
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
                    GlobalStat(label: "Active Devices", value: "\(communityManager.cityRankings.isEmpty ? PilotConfig.deviceCount : communityManager.cityRankings.reduce(0){$0+$1.activeDevices})")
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
