import SwiftUI
import Combine

struct WellnessView: View {
    @ObservedObject private var engine = WellnessEngine.shared
    @EnvironmentObject var so: SensorOrchestrator
    @State private var showCommunityInfo = false

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:20) {
                        if let score = engine.todayScore {
                            scoreHero(score)
                            weekChart
                            componentsGrid(score.components)
                            airQualityCard
                            communityPreviewCard
                            privacyNote
                        } else {
                            loadingCard
                        }
                    }.padding(16)
                }
            }
            .navigationTitle("Wellness")
            .onAppear {
                let cell = so.currentCell ?? GridCell(
                    .init(latitude: 37.3382, longitude: -121.8863))
                engine.fetchAirQuality(for: cell)
                Task { await engine.computeNow() }
            }
            .onReceive(Timer.publish(every:60, on:.main, in:.common)
                .autoconnect()) { _ in
                let cell = so.currentCell ?? GridCell(
                    .init(latitude: 37.3382, longitude: -121.8863))
                engine.fetchAirQuality(for: cell)
            }
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button {
                        Task { await engine.computeNow() }
                    } label: {
                        if engine.isComputing {
                            ProgressView().tint(.cyan).scaleEffect(0.8)
                        } else {
                            Image(systemName:"arrow.clockwise")
                                .foregroundColor(.cyan)
                        }
                    }
                }
            }
            .onAppear {
                // Always fetch air quality on appear
                let cell = so.currentCell ?? GridCell(
                    .init(latitude: 37.3382, longitude: -121.8863))
                engine.fetchAirQuality(for: cell)
                Task { await engine.computeIfStale() }
            }
            .onReceive(Timer.publish(every:60, on:.main, in:.common)
                .autoconnect()) { _ in
                let cell = so.currentCell ?? GridCell(
                    .init(latitude: 37.3382, longitude: -121.8863))
                engine.fetchAirQuality(for: cell)
            }
        }
    }

    // MARK: - Score Hero

    private func scoreHero(_ score: WellnessScore) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius:20)
                .fill(LinearGradient(
                    colors: heroGradient(score.composite),
                    startPoint:.topLeading, endPoint:.bottomTrailing))

            VStack(spacing:14) {
                // Grade badge
                HStack(spacing:6) {
                    Image(systemName: trendIcon(score.trend))
                        .font(.caption).foregroundColor(.white.opacity(0.8))
                    Text(score.trend.rawValue.capitalized)
                        .font(.caption.bold()).foregroundColor(.white.opacity(0.8))
                }
                .padding(.horizontal,12).padding(.vertical,5)
                .background(Color.white.opacity(0.15))
                .clipShape(Capsule())

                // Big score
                Text(String(format:"%.0f", score.composite))
                    .font(.system(size:72, weight:.bold, design:.rounded))
                    .foregroundColor(.white)

                Text(score.grade)
                    .font(.title3.bold()).foregroundColor(.white.opacity(0.9))

                Text("Personal Wellness Score")
                    .font(.subheadline).foregroundColor(.white.opacity(0.6))

                // Last updated
                if let last = engine.lastComputedAt {
                    Text("Updated \(last, style:.relative) ago")
                        .font(.caption2).foregroundColor(.white.opacity(0.4))
                }
            }
            .padding(28)
        }
        .frame(height:260)
    }

    // MARK: - Week Chart

    private var weekChart: some View {
        VStack(alignment:.leading, spacing:12) {
            Text("7-Day History")
                .font(.headline).foregroundColor(.white)

            if engine.weekHistory.isEmpty {
                Text("History builds after your first week of use")
                    .font(.caption).foregroundColor(.white.opacity(0.4))
                    .frame(maxWidth:.infinity, alignment:.center)
                    .padding(.vertical,20)
            } else {
                HStack(alignment:.bottom, spacing:8) {
                    ForEach(engine.weekHistory) { score in
                        VStack(spacing:4) {
                            RoundedRectangle(cornerRadius:4)
                                .fill(gradeColor(score.composite))
                                .frame(
                                    width:32,
                                    height:max(8, CGFloat(score.composite) * 0.8))
                            Text(score.date, format:.dateTime.weekday(.abbreviated))
                                .font(.system(size:9))
                                .foregroundColor(.white.opacity(0.4))
                        }
                    }
                    Spacer()
                }
                .frame(height:90, alignment:.bottom)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Components Grid

    private func componentsGrid(_ c: WellnessComponents) -> some View {
        VStack(alignment:.leading, spacing:12) {
            // Explanation
            VStack(alignment:.leading, spacing:10) {
                Text("WHAT IS THIS SCORE?")
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.5))
                Text("Computed privately on your device from 6 signals — ambient noise, daily activity, sleep quality, heart rate variability, air quality, and network connectivity. No individual signal is ever transmitted. Only your anonymized composite score contributes to the community map.")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.75))
                    .lineSpacing(4)
                HStack(spacing:6) {
                    WellnessSignalPill(icon:"waveform", text:"Acoustic")
                    WellnessSignalPill(icon:"figure.walk", text:"Activity")
                    WellnessSignalPill(icon:"bed.double.fill", text:"Sleep")
                }
                HStack(spacing:6) {
                    WellnessSignalPill(icon:"heart.text.square", text:"HRV")
                    WellnessSignalPill(icon:"wind", text:"Air")
                    WellnessSignalPill(icon:"antenna.radiowaves.left.and.right", text:"Network")
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14)
                .stroke(Color.white.opacity(0.08), lineWidth:0.5))

            Text("Wellness Signals")
                .font(.headline).foregroundColor(.white)

            LazyVGrid(columns:[.init(.flexible()),.init(.flexible())], spacing:12) {
                ForEach(c.asArray, id:\.name) { item in
                    WellnessComponentCard(
                        name: item.name,
                        icon: item.icon,
                        value: item.value,
                        colorName: item.color)
                }
            }
        }
    }

    // MARK: - Air Quality Card

    private var airQualityCard: some View {
        VStack(alignment:.leading, spacing:12) {
            Label("Air Quality", systemImage:"wind")
                .font(.headline).foregroundColor(.white)

            if let aq = engine.airQuality {
                HStack(spacing:16) {
                    VStack(spacing:4) {
                        Text("\(aq.aqi)")
                            .font(.system(size:36, weight:.bold, design:.rounded))
                            .foregroundColor(aqiColor(aq.aqi))
                        Text("AQI").font(.caption2).foregroundColor(.white.opacity(0.4))
                    }
                    VStack(alignment:.leading, spacing:6) {
                        Text(aq.category)
                            .font(.subheadline.bold()).foregroundColor(.white)
                        Text("Primary: \(aq.primaryPollutant)")
                            .font(.caption).foregroundColor(.white.opacity(0.6))
                        Text("Based on your grid cell location")
                            .font(.caption2).foregroundColor(.white.opacity(0.35))
                    }
                    Spacer()
                }

                // AQI bar
                GeometryReader { g in
                    ZStack(alignment:.leading) {
                        RoundedRectangle(cornerRadius:4)
                            .fill(LinearGradient(
                                colors:[.green,.yellow,.orange,.red],
                                startPoint:.leading, endPoint:.trailing))
                            .frame(height:8).opacity(0.4)
                        RoundedRectangle(cornerRadius:4)
                            .fill(Color.white)
                            .frame(width:3, height:16)
                            .offset(x: g.size.width * min(1, Double(aq.aqi)/300.0))
                    }
                }.frame(height:16)

                HStack {
                    Text("0 Good").font(.caption2).foregroundColor(.white.opacity(0.3))
                    Spacer()
                    Text("150 Unhealthy").font(.caption2).foregroundColor(.white.opacity(0.3))
                    Spacer()
                    Text("300+").font(.caption2).foregroundColor(.white.opacity(0.3))
                }
            } else {
                Text("Fetching air quality for your area...")
                    .font(.caption).foregroundColor(.white.opacity(0.4))
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Community Preview Card

    private var communityPreviewCard: some View {
        VStack(alignment:.leading, spacing:12) {
            HStack {
                Label("Community Wellness Map", systemImage:"map.fill")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                Text("v2.0")
                    .font(.caption2.bold())
                    .foregroundColor(.cyan)
                    .padding(.horizontal,8).padding(.vertical,3)
                    .background(Color.cyan.opacity(0.15))
                    .clipShape(Capsule())
            }

            Text("Your wellness score contributes anonymously to a community map showing where neighborhoods may be overstressed, under-rested, or physically inactive.")
                .font(.caption).foregroundColor(.white.opacity(0.6)).lineSpacing(3)

            // Mock community preview
            HStack(spacing:12) {
                CommunityWellnessStat(label:"Your area", value:"74", color:.cyan)
                CommunityWellnessStat(label:"City avg", value:"68", color:.blue)
                CommunityWellnessStat(label:"Your rank", value:"Top 32%", color:.green)
            }
            .padding(12)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius:10))

            HStack(spacing:6) {
                Image(systemName:"lock.fill").font(.caption2).foregroundColor(.green)
                Text("Only your score is shared — never the component breakdown")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }
        }
        .padding(16)
        .background(Color.cyan.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16)
            .stroke(Color.cyan.opacity(0.2), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Privacy Note

    private var privacyNote: some View {
        VStack(alignment:.leading, spacing:10) {
            Label("What is transmitted", systemImage:"lock.shield.fill")
                .font(.subheadline.bold()).foregroundColor(.white)
            VStack(spacing:6) {
                PrivacyRow2(sent:true,  text:"Composite score (e.g. 74/100)")
                PrivacyRow2(sent:true,  text:"Grid cell — never exact location")
                PrivacyRow2(sent:false, text:"Individual component scores")
                PrivacyRow2(sent:false, text:"Your actual step count or sleep hours")
                PrivacyRow2(sent:false, text:"Any personally identifiable information")
            }
        }
        .padding(14)
        .background(Color.green.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:14)
            .stroke(Color.green.opacity(0.2), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:14))
    }

    // MARK: - Loading Card

    private var loadingCard: some View {
        VStack(spacing:16) {
            ProgressView().tint(.cyan).scaleEffect(1.5)
            Text("Computing your wellness score...")
                .font(.subheadline).foregroundColor(.white.opacity(0.6))
            Text("Reading sensors and health data")
                .font(.caption).foregroundColor(.white.opacity(0.4))
        }
        .frame(maxWidth:.infinity)
        .padding(48)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Helpers

    private func heroGradient(_ score: Double) -> [Color] {
        switch score {
        case 85...100: return [Color(red:0.0,green:0.4,blue:0.2), Color(red:0.0,green:0.25,blue:0.15)]
        case 70..<85:  return [Color(red:0.0,green:0.35,blue:0.45), Color(red:0.0,green:0.15,blue:0.3)]
        case 55..<70:  return [Color(red:0.35,green:0.3,blue:0.0), Color(red:0.2,green:0.15,blue:0.0)]
        case 40..<55:  return [Color(red:0.4,green:0.2,blue:0.0), Color(red:0.25,green:0.1,blue:0.0)]
        default:       return [Color(red:0.4,green:0.05,blue:0.05), Color(red:0.25,green:0.0,blue:0.0)]
        }
    }

    private func gradeColor(_ score: Double) -> Color {
        switch score {
        case 85...100: return .green
        case 70..<85:  return .cyan
        case 55..<70:  return .yellow
        case 40..<55:  return .orange
        default:       return .red
        }
    }

    private func aqiColor(_ aqi: Int) -> Color {
        switch aqi {
        case 0...50:   return .green
        case 51...100: return .yellow
        case 101...150: return .orange
        default:        return .red
        }
    }

    private func trendIcon(_ trend: WellnessTrend) -> String {
        switch trend {
        case .improving: return "arrow.up.right"
        case .stable:    return "minus"
        case .declining: return "arrow.down.right"
        }
    }
}

// MARK: - Supporting Views

struct WellnessComponentCard: View {
    let name: String
    let icon: String
    let value: Double
    let colorName: String

    var color: Color {
        switch colorName {
        case "green":  return .green
        case "blue":   return .blue
        case "red":    return .red
        case "cyan":   return .cyan
        case "orange": return .orange
        case "purple": return .purple
        default:       return .white
        }
    }

    var statusLabel: String {
        switch value {
        case 0.85...1.0: return "Excellent"
        case 0.70..<0.85: return "Good"
        case 0.55..<0.70: return "Fair"
        case 0.40..<0.55: return "Low"
        default:          return "Poor"
        }
    }

    var body: some View {
        VStack(alignment:.leading, spacing:8) {
            HStack {
                Image(systemName:icon).foregroundColor(color).font(.subheadline)
                Spacer()
                Text(statusLabel)
                    .font(.caption2.bold()).foregroundColor(color)
            }
            Text(name).font(.caption.bold()).foregroundColor(.white)
            Text(String(format:"%.0f", value * 100))
                .font(.system(size:26, weight:.bold, design:.rounded))
                .foregroundColor(color)
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:3)
                        .fill(Color.white.opacity(0.08)).frame(height:5)
                    RoundedRectangle(cornerRadius:3).fill(color)
                        .frame(width:g.size.width*value, height:5)
                }
            }.frame(height:5)
        }
        .padding(14)
        .background(Color.white.opacity(0.04))
        .overlay(RoundedRectangle(cornerRadius:12)
            .stroke(color.opacity(0.25), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}

struct CommunityWellnessStat: View {
    let label:String; let value:String; let color:Color
    var body: some View {
        VStack(spacing:4) {
            Text(value).font(.system(size:18,weight:.bold,design:.rounded))
                .foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.5))
        }.frame(maxWidth:.infinity)
    }
}

struct PrivacyRow2: View {
    let sent:Bool; let text:String
    var body: some View {
        HStack(spacing:8) {
            Image(systemName:sent ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundColor(sent ? .green : .red).font(.caption)
            Text(text).font(.caption).foregroundColor(.white.opacity(0.7))
            Spacer()
        }
    }
}
struct WellnessSignalPill: View {
    let icon: String; let text: String
    var body: some View {
        HStack(spacing:4) {
            Image(systemName:icon).font(.caption2).foregroundColor(.cyan)
            Text(text).font(.caption2).foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal,8).padding(.vertical,5)
        .background(Color.cyan.opacity(0.08))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.cyan.opacity(0.2), lineWidth:0.5))
    }
}
