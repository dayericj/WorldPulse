import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    @ObservedObject private var score = ContributionScoreManager.shared
    @ObservedObject private var community = CommunityScoreManager.shared
    @ObservedObject private var feed = NamedEventFeedManager.shared
    @ObservedObject private var wellness = WellnessEngine.shared
    @State private var pulse = false
    @State private var isVisible = false

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:16) {
                        heroPulseCard
                        statsRow
                        if !ae.alerts.isEmpty { alertsPreview }
                        wellnessCard
                        scoreCard
                        communityCard
                        if !feed.events.isEmpty { eventsCard }
                        sensorsCard
                    }.padding(16)
                }
            }
            .navigationTitle("WorldPulse Unified")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing:4) {
                        Image(systemName:"lock.shield.fill")
                            .foregroundColor(.green).font(.caption)
                        Text("Private").font(.caption).foregroundColor(.green)
                    }
                }
            }
            
            .onAppear { isVisible = true; pulse = true }
            .onDisappear { isVisible = false; pulse = false }
        }
    }

    private var todayReadingCount: String {
        let count = UploadService.shared.localReadingCount()
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count)/1_000_000.0) }
        if count >= 1000 { return String(format: "%.1fK", Double(count)/1000.0) }
        return "\(count)"
    }

    private var heroPulseCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius:20)
                .fill(LinearGradient(
                    colors:[Color(red:0,green:0.3,blue:0.5),Color(red:0,green:0.1,blue:0.3)],
                    startPoint:.topLeading,endPoint:.bottomTrailing))
            ForEach(0..<3,id:\.self){i in
                Circle().stroke(Color.cyan.opacity(0.25-Double(i)*0.07),lineWidth:1)
                    .frame(width:CGFloat(80+i*50),height:CGFloat(80+i*50))
                    .scaleEffect(pulse ? 1.2:1)
                    .animation(.easeInOut(duration:2).repeatForever(autoreverses:true).delay(Double(i)*0.5),value:pulse)
            }
            VStack(spacing:8){
                Image(systemName:"globe.americas.fill").font(.system(size:50))
                    .foregroundStyle(LinearGradient(colors:[.cyan,.blue],startPoint:.top,endPoint:.bottom))
                Text("LIVE").font(.caption.bold()).foregroundColor(.cyan)
                    .padding(.horizontal,12).padding(.vertical,4)
                    .background(Color.cyan.opacity(0.2)).clipShape(Capsule())
                Text("Planetary Sensor Network").font(.headline).foregroundColor(.white)
                Text(PilotConfig.statusLine).font(.subheadline).foregroundColor(.white.opacity(0.6))
            }
        }
        .frame(height:210)
        .onAppear { if isVisible { pulse = true } }
    }

    private var statsRow: some View {
        HStack(spacing:12) {
            SBox(v:todayReadingCount,  l:"Events Today",   i:"waveform",                  c:.cyan)
            SBox(v:"\(ae.alerts.filter { $0.severity == "high" || $0.severity == "critical" }.count)", l:"Active Alerts",  i:"exclamationmark.triangle", c:.orange)
            SBox(v:"\(score.totalPoints)",     l:"Your Score",     i:"star.fill",                c:.yellow)
        }
    }

    private var alertsPreview: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Active Signals").font(.headline).foregroundColor(.white)
            ForEach(ae.alerts.prefix(3)){a in ARow(a:a)}
        }
    }

    private var scoreCard: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("Your Contribution",systemImage:"star.circle.fill")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                HStack(spacing:6){
                    Image(systemName:score.level.icon)
                    Text(score.level.name)
                }
                .font(.caption.bold()).foregroundColor(.cyan)
                .padding(.horizontal,10).padding(.vertical,4)
                .background(Color.cyan.opacity(0.15)).clipShape(Capsule())
            }
            HStack(alignment:.lastTextBaseline,spacing:6){
                Text("\(score.totalPoints)")
                    .font(.system(size:34,weight:.bold,design:.rounded)).foregroundColor(.white)
                Text("pts").font(.subheadline).foregroundColor(.white.opacity(0.5))
                Spacer()
                if score.streak.currentStreakDays > 0 {
                    HStack(spacing:4){
                        Image(systemName:"flame.fill").foregroundColor(.orange).font(.caption)
                        Text("\(score.streak.currentStreakDays) day streak")
                            .font(.caption.bold()).foregroundColor(.orange)
                    }
                    .padding(.horizontal,10).padding(.vertical,4)
                    .background(Color.orange.opacity(0.12)).clipShape(Capsule())
                }
            }
            if let next = score.nextLevel {
                VStack(spacing:5){
                    GeometryReader{g in
                        ZStack(alignment:.leading){
                            RoundedRectangle(cornerRadius:4).fill(Color.white.opacity(0.1)).frame(height:7)
                            RoundedRectangle(cornerRadius:4).fill(Color.cyan)
                                .frame(width:g.size.width*score.progressToNextLevel,height:7)
                        }
                    }.frame(height:7)
                    HStack{
                        Text(score.level.name).font(.caption2).foregroundColor(.white.opacity(0.4))
                        Spacer()
                        Text("\(next.requiredPoints-score.totalPoints) pts to \(next.name)")
                            .font(.caption2).foregroundColor(.white.opacity(0.4))
                    }
                }
            }
            Text(score.impactSummary)
                .font(.caption).foregroundColor(.white.opacity(0.6))
                .padding(10).background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius:8))
            HStack(spacing:0){
                MiniStat(label:"This Week",  value:"\(score.weeklyPoints)",  color:.cyan)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"This Month", value:"\(score.monthlyPoints)", color:.blue)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"All Time",   value:"\(score.totalPoints)",   color:.purple)
            }
            .background(Color.white.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:10))
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.yellow.opacity(0.2),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    private var wellnessCard: some View {
        VStack(alignment:.leading, spacing:12) {
            HStack {
                Label("Today's Wellness", systemImage:"figure.mind.and.body")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                if let score = wellness.todayScore {
                    Text(score.grade)
                        .font(.caption.bold())
                        .foregroundColor(wellnessGradeColor(score.composite))
                        .padding(.horizontal,10).padding(.vertical,4)
                        .background(wellnessGradeColor(score.composite).opacity(0.15))
                        .clipShape(Capsule())
                }
            }

            if let score = wellness.todayScore {
                HStack(alignment:.lastTextBaseline, spacing:6) {
                    Text(String(format:"%.0f", score.composite))
                        .font(.system(size:42, weight:.bold, design:.rounded))
                        .foregroundColor(wellnessGradeColor(score.composite))
                    Text("/ 100")
                        .font(.subheadline).foregroundColor(.white.opacity(0.4))
                    Spacer()
                    Image(systemName: score.trend.icon)
                        .foregroundColor(trendCol(score.trend))
                    Text(score.trend.rawValue.capitalized)
                        .font(.caption).foregroundColor(trendCol(score.trend))
                }

                // Mini component bars
                VStack(spacing:6) {
                    ForEach(score.components.asArray.prefix(3), id:\.name) { item in
                        HStack(spacing:8) {
                            Image(systemName:item.icon)
                                .font(.caption2)
                                .foregroundColor(componentColor(item.color))
                                .frame(width:14)
                            Text(item.name)
                                .font(.caption2).foregroundColor(.white.opacity(0.6))
                                .frame(width:65, alignment:.leading)
                            GeometryReader { g in
                                ZStack(alignment:.leading) {
                                    RoundedRectangle(cornerRadius:3)
                                        .fill(Color.white.opacity(0.08))
                                        .frame(height:5)
                                    RoundedRectangle(cornerRadius:3)
                                        .fill(componentColor(item.color))
                                        .frame(width:g.size.width*item.value, height:5)
                                }
                            }.frame(height:5)
                            Text(String(format:"%.0f", item.value*100))
                                .font(.caption2.monospaced())
                                .foregroundColor(.white.opacity(0.4))
                                .frame(width:28, alignment:.trailing)
                        }
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius:8))

                Text("See full breakdown in Wellness tab")
                    .font(.caption).foregroundColor(.cyan.opacity(0.7))

            } else {
                HStack(spacing:10) {
                    ProgressView().tint(.cyan).scaleEffect(0.7)
                    Text("Computing wellness score...")
                        .font(.caption).foregroundColor(.white.opacity(0.4))
                }
                .onAppear {
                    Task { await wellness.computeNow() }
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16)
            .stroke(Color.cyan.opacity(0.2), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    private func wellnessGradeColor(_ score: Double) -> Color {
        switch score {
        case 85...100: return .green
        case 70..<85:  return .cyan
        case 55..<70:  return .yellow
        case 40..<55:  return .orange
        default:       return .red
        }
    }

    private func trendCol(_ trend: WellnessTrend) -> Color {
        switch trend {
        case .improving: return .green
        case .stable:    return .blue
        case .declining: return .orange
        }
    }

    private func componentColor(_ name: String) -> Color {
        switch name {
        case "green":  return .green
        case "blue":   return .blue
        case "red":    return .red
        case "cyan":   return .cyan
        case "orange": return .orange
        case "purple": return .purple
        default:       return .white
        }
    }

    private var communityCard: some View {
        VStack(alignment:.leading,spacing:12){
            Label("Global Network This Week",systemImage:"person.3.fill")
                .font(.headline).foregroundColor(.white)
            HStack(spacing:0){
                MiniStat(label:"Global Signals", value:formatBig(community.globalWeeklyTotal), color:.cyan)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"Active Cities",  value:"\(community.cityRankings.count)+",   color:.blue)
                Divider().background(Color.white.opacity(0.1)).frame(height:32)
                MiniStat(label:"Your Percentile",value:"Top \(100-community.userGridPercentile)%", color:.green)
            }
            .background(Color.white.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:10))
            if let top = community.cityRankings.max(by:{$0.weeklySignals < $1.weeklySignals}){
                HStack(spacing:8){
                    Image(systemName:"trophy.fill").foregroundColor(.yellow).font(.caption)
                    Text("\(top.cityName) leads this week with \(top.formattedWeekly) signals")
                        .font(.caption).foregroundColor(.white.opacity(0.65))
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.blue.opacity(0.2),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    private var eventsCard: some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Label("Your Recent Events",systemImage:"antenna.radiowaves.left.and.right")
                    .font(.headline).foregroundColor(.white)
                Spacer()
                if feed.unreadCount > 0 {
                    Text("\(feed.unreadCount) new")
                        .font(.caption.bold()).foregroundColor(.cyan)
                        .padding(.horizontal,8).padding(.vertical,3)
                        .background(Color.cyan.opacity(0.15)).clipShape(Capsule())
                }
            }
            ForEach(feed.events.prefix(2)){event in
                HStack(spacing:12){
                    ZStack{
                        Circle().fill(event.severity.color.opacity(0.15)).frame(width:36,height:36)
                        Image(systemName:event.sensorIcon).foregroundColor(event.severity.color).font(.caption)
                    }
                    VStack(alignment:.leading,spacing:2){
                        Text(event.eventTitle).font(.caption.bold()).foregroundColor(.white).lineLimit(1)
                        Text("\(event.formattedDevices) devices · \(event.timeAgo)")
                            .font(.caption2).foregroundColor(.white.opacity(0.45))
                    }
                    Spacer()
                    if event.officialConfirmation != nil {
                        Image(systemName:"checkmark.shield.fill").foregroundColor(.green).font(.caption)
                    }
                }
                .padding(10).background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius:9))
            }
            Text("See all events in the Events tab")
                .font(.caption).foregroundColor(.cyan.opacity(0.7))
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.cyan.opacity(0.15),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    private var sensorsCard: some View {
        VStack(alignment:.leading,spacing:8){
            Text("Active Sensors").font(.headline).foregroundColor(.white)
            LazyVGrid(columns:Array(repeating:.init(.flexible()),count:3),spacing:10){
                ForEach(["location","motion","audio","network","compute","health","barometric","seismic"],id:\.self){s in
                    SBadge(n:s,active:so.activeSensors.contains(s))
                }
            }
        }
        .padding(16).background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    private func formatBig(_ n:Int)->String{
        if n>=1_000_000_000{return String(format:"%.1fB",Double(n)/1_000_000_000)}
        if n>=1_000_000{return String(format:"%.1fM",Double(n)/1_000_000)}
        if n>=1_000{return String(format:"%.0fK",Double(n)/1_000)}
        return "\(n)"
    }
}

struct MiniStat: View {
    let label:String; let value:String; let color:Color
    var body: some View {
        VStack(spacing:3){
            Text(value).font(.system(size:14,weight:.bold,design:.rounded)).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.45))
        }.frame(maxWidth:.infinity).padding(.vertical,8)
    }
}

struct SBox: View {
    let v:String; let l:String; let i:String; let c:Color
    var body: some View {
        VStack(spacing:6){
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
    var c:Color{a.severity=="critical" ? .red:a.severity=="high" ? .orange:a.severity=="medium" ? .yellow:.blue}
    var body: some View {
        HStack(spacing:12){
            ZStack{
                Circle().fill(c.opacity(0.15)).frame(width:42,height:42)
                Image(systemName:a.type=="seismic" ? "waveform.path":a.type=="health" ? "heart.text.square":"exclamationmark.triangle").foregroundColor(c)
            }
            VStack(alignment:.leading,spacing:2){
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
    var icon:String{switch n{case "location":return "location.fill";case "motion":return "waveform.path";case "audio":return "waveform";case "network":return "antenna.radiowaves.left.and.right";case "compute":return "cpu.fill";case "barometric":return "barometer";case "seismic":return "waveform.path.ecg";case "health":return "heart.fill";default:return "dot.radiowaves.right"}}
    var body: some View {
        VStack(spacing:5){
            Image(systemName:icon).font(.headline).foregroundColor(active ? .cyan:.white.opacity(0.25))
            Text(n.capitalized).font(.system(size:9)).foregroundColor(active ? .white.opacity(0.8):.white.opacity(0.25))
        }.frame(maxWidth:.infinity).padding(.vertical,12)
        .background(active ? Color.cyan.opacity(0.1):Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius:10).stroke(active ? Color.cyan.opacity(0.4):Color.white.opacity(0.07),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:10))
    }
}
