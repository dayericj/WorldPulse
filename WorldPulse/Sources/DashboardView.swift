import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    @State private var pulse = false
    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 20)
                                .fill(LinearGradient(colors:[Color(red:0,green:0.3,blue:0.5),Color(red:0,green:0.1,blue:0.3)],startPoint:.topLeading,endPoint:.bottomTrailing))
                            ForEach(0..<3, id: \.self) { i in
                                Circle().stroke(Color.cyan.opacity(0.25-Double(i)*0.07),lineWidth:1)
                                    .frame(width:CGFloat(80+i*50),height:CGFloat(80+i*50))
                                    .scaleEffect(pulse ? 1.2:1)
                                    .animation(.easeInOut(duration:2).repeatForever(autoreverses:true).delay(Double(i)*0.5),value:pulse)
                            }
                            VStack(spacing: 8) {
                                Image(systemName:"globe.americas.fill").font(.system(size:50))
                                    .foregroundStyle(LinearGradient(colors:[.cyan,.blue],startPoint:.top,endPoint:.bottom))
                                Text("LIVE").font(.caption.bold()).foregroundColor(.cyan)
                                    .padding(.horizontal,12).padding(.vertical,4)
                                    .background(Color.cyan.opacity(0.2)).clipShape(Capsule())
                                Text("Planetary Sensor Network").font(.headline).foregroundColor(.white)
                                Text("1.5B devices · Real-time").font(.subheadline).foregroundColor(.white.opacity(0.6))
                            }
                        }.frame(height:210).onAppear { pulse = true }
                        HStack(spacing:12) {
                            SBox(v:"847K",l:"Events Today",i:"waveform",c:.cyan)
                            SBox(v:"\(ae.alerts.count)",l:"Active Alerts",i:"exclamationmark.triangle",c:.orange)
                            SBox(v:"\(so.contributionScore)",l:"Your Score",i:"star.fill",c:.yellow)
                        }
                        if !ae.alerts.isEmpty {
                            VStack(alignment:.leading,spacing:8) {
                                Text("Active Signals").font(.headline).foregroundColor(.white)
                                ForEach(ae.alerts.prefix(3)) { a in ARow(a:a) }
                            }
                        }
                        VStack(alignment:.leading,spacing:8) {
                            Text("Active Sensors").font(.headline).foregroundColor(.white)
                            LazyVGrid(columns:Array(repeating:.init(.flexible()),count:3),spacing:10) {
                                ForEach(["location","motion","audio","network","compute","health"],id:\.self) { s in
                                    SBadge(n:s,active:so.activeSensors.contains(s))
                                }
                            }
                        }
                    }.padding(16)
                }
            }.navigationTitle("WorldPulse")
        }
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
    let a: WPAlert
    var c: Color { a.severity=="critical" ? .red : a.severity=="high" ? .orange : a.severity=="medium" ? .yellow : .blue }
    var body: some View {
        HStack(spacing:12) {
            ZStack {
                Circle().fill(c.opacity(0.15)).frame(width:42,height:42)
                Image(systemName:a.type=="seismic" ? "waveform.path" : a.type=="health" ? "heart.text.square" : "exclamationmark.triangle").foregroundColor(c)
            }
            VStack(alignment:.leading,spacing:2) {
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
    let n: String; let active: Bool
    var icon: String { switch n { case "location": return "location.fill"; case "motion": return "waveform.path"; case "audio": return "waveform"; case "network": return "antenna.radiowaves.left.and.right"; case "compute": return "cpu"; default: return "heart" } }
    var body: some View {
        VStack(spacing:5) {
            Image(systemName:icon).font(.headline).foregroundColor(active ? .cyan : .white.opacity(0.25))
            Text(n.capitalized).font(.system(size:9)).foregroundColor(active ? .white.opacity(0.8) : .white.opacity(0.25))
        }.frame(maxWidth:.infinity).padding(.vertical,12)
        .background(active ? Color.cyan.opacity(0.1) : Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius:10).stroke(active ? Color.cyan.opacity(0.4) : Color.white.opacity(0.07),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:10))
    }
}