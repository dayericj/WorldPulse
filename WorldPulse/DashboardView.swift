// DashboardView.swift
// WorldPulse — Dashboard (updated to use ContributionScoreManager)

import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    @StateObject private var score = ContributionScoreManager.shared
    @StateObject private var community = CommunityScoreManager.shared
    @StateObject private var feed = NamedEventFeedManager.shared
    @State private var pulse = false

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:16) {
                        heroPulseCard
                        statsRow
                        if !ae.alerts.isEmpty { alertsPreview }
                        scoreCard
                        communityCard
                        if !feed.events.isEmpty { eventsCard }
                        sensorsCard
                    }.padding(16)
                }
            }
            .navigationTitle("WorldPulse")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    // MARK: - Hero

    private var heroPulseCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius:20)
                .fill(LinearGradient(
                    colors:[Color(red:0,green:0.3,blue:0.5),Color(red:0,green:0.1,blue:0.3)],
                    startPoint:.topLeading, endPoint:.bottomTrailing))
            ForEach(0..<3, id:\.self) { i in
                Circle()
                    .stroke(Color.cyan.opacity(0.25-Double(i)*0.07), lineWidth:1)
                    .frame(width:CGFloat(80+i*50), height:CGFloat(80+i*50))
                    .scaleEffect(pulse ? 1.2 : 1)
                    .animation(.easeInOut(duration:2).repeatForever(autoreverses:true).delay(Double(i)*0.5), value:pulse)
            }
            VStack(spacing:8) {
                Image(systemName:"globe.americas.fill")
                    .font(.system(size:50))
                    .foregroundStyle(LinearGradient(colors:[.cyan,.blue], startPoint:.top, endPoint:.bottom))
                Text("LIVE").font(.caption.bold()).foregroundColor(.cyan)
                    .padding(.horizontal,12).padding(.vertical,4)
                    .background(Color.cyan.opacity(0.2)).clipShape(Capsule())
                Text("Planetary Sensor Network").font(.headline).foregroundColor(.white)
                Text("1.5B devices · Real-time").font(.subheadline).foregroundColor(.white.opacity(0.6))
            }
        }
        .frame(height:210)
        .onAppear { pulse = true }
    }

    // MARK: - Stats Row

    private var statsRow: some View {
        HStack(spacing:12) {
            SBox(v:"847K",  l:"Events Today",   i:"waveform",                 c:.cyan)
            SBox(v:"\(ae.alerts.count)", l:"Active Alerts", i:"exclamationmark.triangle", c:.orange)
            SBox(v:"\(score.totalPoints.formatted())", l:"Your Score", i:"star.fill", c:.yellow)
        }
    }

    // MARK: - Alerts Preview

    private var alertsPreview: some View {
        VStack(alignment:.leading, spacing:8) {
            Text("Active Signals").font(.headline).foregroundColor(.white)
            ForEach(ae.alerts.prefix(3)) { a in ARow(a:a) }
        }
    }

    // MARK: - Score Card (new — wired to ContributionScoreManager)

    private var scoreCard: some View {
        VStack(alignment:.leading, spacing:14) {
            HStack {
                Label("Your Contribution", systemImage:"star.circle.fill")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                HStack(spacing:6) {
                    Image(systemName:score.level.icon)
                    Text(score.level.name)
                }
                .font(.caption.bold())
                .foregroundColor(.cyan)
                .padding(.horizontal,10).padding(.vertical,4)
                .background(Color.cyan.opacity(0.15))
                .clipShape(Capsule())
            }

            // Points and progress
            HStack(alignment:.lastTextBaseline, spacing:6) {
                Text("\(score.totalPoints.formatted())")
                    .font(.system(size:34, weight:.bold, design:.rounded))
                    .foregroundColor(.white)
                Text("pts")
                    .font(.subheadline).foregroundColor(.white.opacity(0.5))
                Spacer()
                if score.streak.currentStreakDays > 0 {
                    HStack(spacing:4) {
                        Image(systemName:"flame.fill").foregroundColor(.orange).font(.caption)
                        Text("\(score.streak.currentStreakDays) day streak")
                            .font(.caption.bold()).foregroundColor(.orange)
                    }
                    .padding(.horizontal,10).padding(.vertical,4)
                    .background(Color.orange.opacity(0.12))
                    .clipShape(Capsule())
                }
            }

            // Progress bar to next level
            if let next = score.nextLevel {
                VStack(spacing:5) {
                    GeometryReader { g in
                        ZStack(alignment:.leading) {
                            RoundedRectangle(cornerRadius:4).fill(Color.white.opacity(0.1)).frame(height:7)
                            RoundedRectangle(cornerRadius:4).fill(Color.cyan)
                                .frame(width:g.size.width * score.progressToNextLevel, height:7)
                        }
                    }.frame(height:7)
                    HStack {
                        Text(score.level.name).font(.caption2).foregroundColor(.white.opacity(0.4))
                        Spacer()
                        Text("\((next.requiredPoints - score.totalPoints).formatted()) pts to \(next.name)")
                            .font(.caption2).foregroundColor(.white.opacity(0.4))
                    }
                }
            }

            // Impact summary
            Text(score.impactSummary)
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
                .padding(10)
                .background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius:8))

            // Period stats
            HStack(spacing:0) {
                MiniStat(label:"This Week",  value:"\(score.weeklyPoints.formatted())",  color:.cyan)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"This Month", value:"\(score.monthlyPoints.formatted())", color:.blue)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"All Time",   value:"\(score.totalPoints.formatted())",   color:.purple)
            }
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius:10))
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.yellow.opacity(0.2), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Community Card (new — wired to CommunityScoreManager)

    private var communityCard: some View {
        VStack(alignment:.leading, spacing:12) {
            Label("Global Network This Week", systemImage:"person.3.fill")
                .font(.headline).foregroundColor(.white)

            HStack(spacing:0) {
                MiniStat(label:"Global Signals",
                    value:formatBig(community.globalWeeklyTotal), color:.cyan)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"Active Cities",
                    value:"\(community.cityRankings.count)+", color:.blue)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"Your Percentile",
                    value:"Top \(100-community.userGridPercentile)%", color:.green)
            }
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius:10))

            // Top city this week
            if let top = community.cityRankings.max(by: { $0.weeklySignals < $1.weeklySignals }) {
                HStack(spacing:10) {
                    Image(systemName:"trophy.fill").foregroundColor(.yellow).font(.caption)
                    Text("\(top.cityName) leads this week with \(top.formattedWeekly) signals")
                        .font(.caption).foregroundColor(.white.opacity(0.65))
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.blue.opacity(0.2), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Events Card (new — wired to NamedEventFeedManager)

    private var eventsCard: some View {
        VStack(alignment:.leading, spacing:12) {
            HStack {
                Label("Your Recent Events", systemImage:"antenna.radiowaves.left.and.right")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                if feed.unreadCount > 0 {
                    Text("\(feed.unreadCount) new")
                        .font(.caption.bold()).foregroundColor(.cyan)
                        .padding(.horizontal,8).padding(.vertical,3)
                        .background(Color.cyan.opacity(0.15)).clipShape(Capsule())
                }
            }

            ForEach(feed.events.prefix(2)) { event in
                HStack(spacing:12) {
                    ZStack {
                        Circle().fill(event.severity.color.opacity(0.15)).frame(width:36,height:36)
                        Image(systemName:event.sensorIcon)
                            .foregroundColor(event.severity.color).font(.caption)
                    }
                    VStack(alignment:.leading, spacing:2) {
                        Text(event.eventTitle)
                            .font(.caption.bold()).foregroundColor(.white).lineLimit(1)
                        Text("\(event.formattedDevices) devices · \(event.timeAgo)")
                            .font(.caption2).foregroundColor(.white.opacity(0.45))
                    }
                    Spacer()
                    if event.officialConfirmation != nil {
                        Image(systemName:"checkmark.shield.fill")
                            .foregroundColor(.green).font(.caption)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius:9))
            }

            Text("See all events in the Events tab →")
                .font(.caption).foregroundColor(.cyan.opacity(0.7))
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.cyan.opacity(0.15), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Sensors Card

    private var sensorsCard: some View {
        VStack(alignment:.leading, spacing:8) {
            Text("Active Sensors").font(.headline).foregroundColor(.white)
            LazyVGrid(columns:Array(repeating:.init(.flexible()),count:3), spacing:10) {
                ForEach(["location","motion","audio","network","compute","health"], id:\.self) { s in
                    SBadge(n:s, active:so.activeSensors.contains(s))
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Helpers

    private func formatBig(_ n: Int) -> String {
        if n >= 1_000_000_000 { return String(format:"%.1fB", Double(n)/1_000_000_000) }
        if n >= 1_000_000     { return String(format:"%.1fM", Double(n)/1_000_000) }
        if n >= 1_000         { return String(format:"%.0fK", Double(n)/1_000) }
        return "\(n)"
    }
}

// MARK: - Supporting Views

struct MiniStat: View {
    let label:String; let value:String; let color:Color
    var body: some View {
        VStack(spacing:3) {
            Text(value).font(.system(size:14,weight:.bold,design:.rounded)).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.45))
        }.frame(maxWidth:.infinity).padding(.vertical,8)
    }
}

struct SBox: View {
    let v:String; let l:String; let i:String; let c:Color
    var body: some View {
        VStack(spacing:6) {
            Image(systemName:i).font(.title3).foregroundColor(c)
            Text(v).font(.system(size:18,weight:.bold,design:.rounded)).foregroundColor(.white)
            Text(l).font(.caption2).foregroundColor(.white.opacity(0.5)).multilineTextAlignment(.center)
        }.frame(maxWidth:.infinity).padding(.vertical,14)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:14).stroke(c.opacity(0.3),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:14))
    }
}

struct ARow: View {
    let a:WPAlert
    var c:Color { a.severity=="critical" ? .red : a.severity=="high" ? .orange : a.severity=="medium" ? .yellow : .blue }
    var body: some View {
        HStack(spacing:12) {
            ZStack {
                Circle().fill(c.opacity(0.15)).frame(width:42,height:42)
                Image(systemName:a.type=="seismic" ? "waveform.path" : a.type=="health" ? "heart.text.square" : "exclamationmark.triangle").foregroundColor(c)
            }
            VStack(alignment:.leading, spacing:2) {
                Text(a.title).font(.subheadline.bold()).foregroundColor(.white).lineLimit(2)
                Text("\(a.deviceCount) devices · \(a.timeAgo)").font(.caption).foregroundColor(.white.opacity(0.5))
            }
            Spacer()
            Text(a.severity.uppercased()).font(.caption2.bold()).foregroundColor(c)
                .padding(.horizontal,7).padding(.vertical,3).background(c.opacity(0.15)).clipShape(Capsule())
        }.padding(12).background(Color.white.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius:12))
    }
}

struct SBadge: View {
    let n:String; let active:Bool
    var icon:String { switch n { case "location":return "location.fill"; case "motion":return "waveform.path"; case "audio":return "waveform"; case "network":return "antenna.radiowaves.left.and.right"; case "compute":return "cpu"; default:return "heart" } }
    var body: some View {
        VStack(spacing:5) {
            Image(systemName:icon).font(.headline).foregroundColor(active ? .cyan:.white.opacity(0.25))
            Text(n.capitalized).font(.system(size:9)).foregroundColor(active ? .white.opacity(0.8):.white.opacity(0.25))
        }.frame(maxWidth:.infinity).padding(.vertical,12)
        .background(active ? Color.cyan.opacity(0.1):Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius:10).stroke(active ? Color.cyan.opacity(0.4):Color.white.opacity(0.07),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:10))
    }
}