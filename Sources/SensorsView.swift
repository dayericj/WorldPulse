
import SwiftUI
import Combine
struct SensorsView: View {
    @EnvironmentObject var so: SensorOrchestrator
    var body: some View {
        NavigationView{ZStack{Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
            ScrollView{VStack(spacing:12){
                if let c=so.currentCell{HStack(spacing:14){Image(systemName:"location.square.fill").font(.largeTitle).foregroundColor(.cyan)
                    VStack(alignment:.leading,spacing:4){Text("Current Grid Cell").font(.headline).foregroundColor(.white)
                        Text("Lat:\(c.lat) Lon:\(c.lon)").font(.subheadline.monospaced()).foregroundColor(.cyan)
                        Text("5km radius - Exact location never stored").font(.caption).foregroundColor(.green)}
                    Spacer()}.padding(16).background(Color.cyan.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius:14).stroke(Color.cyan.opacity(0.3),lineWidth:1)).clipShape(RoundedRectangle(cornerRadius:14))}
                // Active sensor badges
                if !so.activeSensors.isEmpty {
                    LazyVGrid(columns:[.init(.flexible()),.init(.flexible()),.init(.flexible())],
                              spacing:8) {
                        ForEach(Array(so.activeSensors).sorted(), id:\.self) { s in
                            HStack(spacing:4) {
                                Circle().fill(Color.green).frame(width:6,height:6)
                                Text(s.capitalized)
                                    .font(.caption2).foregroundColor(.white)
                            }
                            .padding(.horizontal,10).padding(.vertical,6)
                            .background(Color.green.opacity(0.1))
                            .clipShape(Capsule())
                        }
                    }
                }

                Text("Recent Readings").font(.headline).foregroundColor(.white).frame(maxWidth:.infinity,alignment:.leading)
                ForEach(so.recentReadings.prefix(30)){r in
                    HStack(spacing:10) {
                        Circle().fill(rc(r.sensorType)).frame(width:10,height:10)
                        VStack(alignment:.leading, spacing:2) {
                            Text(sensorDisplayName(r.sensorType))
                                .font(.subheadline).foregroundColor(.white)
                            Text(sensorLabel(r))
                                .font(.caption).foregroundColor(rc(r.sensorType).opacity(0.8))
                        }
                        Spacer()
                        VStack(alignment:.trailing, spacing:2) {
                            Text(String(format:"%.3f",r.value))
                                .font(.subheadline.monospaced()).foregroundColor(rc(r.sensorType))
                            Text(r.timestamp,style:.time)
                                .font(.caption).foregroundColor(.white.opacity(0.4))
                        }
                    }.padding(12).background(Color.white.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius:10))
                }
                if so.recentReadings.isEmpty {
                    VStack(spacing:12) {
                        ProgressView().tint(.cyan)
                        Text("Sensors starting...")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.5))
                        Text(so.currentCell == nil ?
                            "Waiting for location..." :
                            "Location ready — collecting readings")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.35))
                        Text("Active: \(so.activeSensors.sorted().joined(separator:", "))")
                            .font(.caption)
                            .foregroundColor(.cyan.opacity(0.6))
                    }
                    .padding(30)
                    .frame(maxWidth:.infinity)
                    .background(Color.white.opacity(0.03))
                    .clipShape(RoundedRectangle(cornerRadius:12))
                }
            }.padding(16)}
        }.navigationTitle("My Sensors")
            .onReceive(Timer.publish(every:30, on:.main, in:.common)
                .autoconnect()) { _ in
                // Force view refresh every 30s
                so.objectWillChange.send()
            }
            .onReceive(Timer.publish(every:30, on:.main, in:.common)
                .autoconnect()) { _ in
                // Force view refresh every 30s
                so.objectWillChange.send()
            }}
    }
    func sensorDisplayName(_ type: String) -> String {
        switch type {
        case "location":        return "Location"
        case "motion":          return "Motion"
        case "audio":           return "Audio"
        case "network":         return "Network"
        case "compute":         return "Compute"
        case "health":          return "Health"
        case "barometric":      return "Barometric"
        case "seismic":         return "Seismic"
        case "seismic_tremor":  return "Seismic Tremor"
        case "acoustic_impact": return "Acoustic Impact"
        case "barometric_drop": return "Pressure Drop"
        case "barometric_spike": return "Pressure Spike"
        default:                return type.replacingOccurrences(of:"_", with:" ").capitalized
        }
    }

    

    func sensorLabel(_ r: SensorReading) -> String {
        switch r.sensorType {
        case "location":
            return "Grid cell active"
        case "motion":
            let pct = Int(r.value * 100)
            return pct < 5 ? "Still" : pct < 30 ? "Light motion" : "Strong motion"
        case "audio":
            let pct = Int(r.value * 100)
            return pct < 5 ? "Quiet" : pct < 50 ? "Moderate" : "Loud"
        case "network":
            switch r.value {
            case 1.0:        return "WiFi"
            case 0.8..<1.0:  return "5G"
            case 0.6..<0.8:  return "LTE"
            case 0.4..<0.6:  return "3G"
            case 0.0:        return "Offline"
            default:         return "Connected"
            }
        case "compute":
            let pct = Int(r.value * 100)
            return "\(pct)% available"
        case "barometric":
            if r.value > 0 {
                let hpa = r.value * 1100.0
                return hpa > 1000 && hpa < 1025 ? "Normal range" :
                       hpa <= 1000 ? "Low pressure" : "High pressure"
            }
            return "Pressure reading"
        case "seismic_tremor":
            return r.value < 0.1 ? "Light tremor" :
                   r.value < 0.3 ? "Moderate tremor" : "Strong tremor"
        case "acoustic_impact":
            return "Loud acoustic event detected"
        case "barometric_drop":
            return "Pressure dropping"
        case "barometric_spike":
            return "Pressure rising"
        case "health":
            let ws = WellnessEngine.shared
            if let score = ws.todayScore {
                return String(format:"%.0f/100 wellness", score.composite)
            }
            return "Computing..."
        default:
            return ""
        }
    }

    func rc(_ t:String)->Color{
        switch t {
        case "location":    return .cyan
        case "motion":      return .orange
        case "audio":       return .purple
        case "network":     return .yellow
        case "compute":     return .blue
        case "health":      return .red
        case "barometric":  return .teal
        case "seismic_tremor": return .orange
        case "acoustic_impact": return .red
        case "barometric_drop": return .blue
        default:            return .green
        }
    }
}
