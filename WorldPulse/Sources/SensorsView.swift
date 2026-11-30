import SwiftUI

struct SensorsView: View {
    @EnvironmentObject var so: SensorOrchestrator
    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:12) {
                        if let c = so.currentCell {
                            HStack(spacing:14) {
                                Image(systemName:"location.square.fill").font(.largeTitle).foregroundColor(.cyan)
                                VStack(alignment:.leading,spacing:4) {
                                    Text("Current Grid Cell").font(.headline).foregroundColor(.white)
                                    Text("Lat:\(c.lat) Lon:\(c.lon)").font(.subheadline.monospaced()).foregroundColor(.cyan)
                                    Text("±5km · Exact location never stored").font(.caption).foregroundColor(.green)
                                }
                                Spacer()
                            }.padding(16).background(Color.cyan.opacity(0.08))
                            .overlay(RoundedRectangle(cornerRadius:14).stroke(Color.cyan.opacity(0.3),lineWidth:1))
                            .clipShape(RoundedRectangle(cornerRadius:14))
                        }
                        Text("Recent Readings").font(.headline).foregroundColor(.white).frame(maxWidth:.infinity,alignment:.leading)
                        ForEach(so.recentReadings.prefix(30)) { r in
                            HStack {
                                Circle().fill(rc(r.sensorType)).frame(width:10,height:10)
                                Text(r.sensorType.capitalized).font(.subheadline).foregroundColor(.white)
                                Spacer()
                                Text(String(format:"%.3f",r.value)).font(.subheadline.monospaced()).foregroundColor(rc(r.sensorType))
                                Text(r.timestamp,style:.time).font(.caption).foregroundColor(.white.opacity(0.4))
                            }.padding(12).background(Color.white.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:10))
                        }
                        if so.recentReadings.isEmpty {
                            Text("Sensors initializing...").foregroundColor(.white.opacity(0.4)).padding(30)
                        }
                    }.padding(16)
                }
            }.navigationTitle("My Sensors")
        }
    }
    func rc(_ t: String) -> Color { switch t { case "location": return .cyan; case "motion": return .orange; case "audio": return .red; default: return .green } }
}