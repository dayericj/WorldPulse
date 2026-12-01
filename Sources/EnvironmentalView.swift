import SwiftUI
import Combine

struct EnvironmentalView: View {
    @EnvironmentObject private var mon: EnvironmentalMonitor
    @EnvironmentObject var so: SensorOrchestrator
    @Environment(\.scenePhase) private var scenePhase

    var tc: Color {
        mon.pressureTrend == "Falling" ? .orange :
        mon.pressureTrend == "Rising"  ? .green : .blue
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:16) {
                        statusBanner
                        HStack(spacing:12) {
                            EGauge(t:"Pressure",
                                v:String(format:"%.1f", mon.currentPressure),
                                u:"hPa",
                                i:"barometer", c:.cyan,
                                f:max(0,min(1,(mon.currentPressure-950)/100)),
                                context: mon.currentPressure > 1000 && mon.currentPressure < 1025 ?
                                    "Normal range" : mon.currentPressure <= 1000 ?
                                    "Low pressure" : "High pressure")
                            EGauge(t:"Acoustic (Est.)",
                                v:String(format:"%.0f%%", mon.acousticLevel*100),
                                u:"level", i:"waveform", c:.purple,
                                f:mon.acousticLevel,
                                context: mon.acousticLevel < 0.1 ? "Quiet" :
                                    mon.acousticLevel < 0.4 ? "Moderate" : "Loud")
                        }
                        VStack(alignment:.leading, spacing:12) {
                            HStack(spacing:14) {
                                Image(systemName:"cloud.fill")
                                    .font(.title2).foregroundColor(.cyan)
                                VStack(alignment:.leading, spacing:4) {
                                    Text("Pressure Trend")
                                        .font(.headline).foregroundColor(.white)
                                    Text(mon.pressureTrend)
                                        .font(.subheadline.bold()).foregroundColor(tc)
                                }
                                Spacer()
                            }
                            // Sea Level Pressure
                            VStack(alignment:.leading, spacing:6) {
                                Text("Sea Level Pressure")
                                    .font(.caption).foregroundColor(.white.opacity(0.5))
                                HStack(alignment:.lastTextBaseline, spacing:4) {
                                    Text(String(format:"%.2f", mon.currentPressure))
                                        .font(.title2.bold().monospaced()).foregroundColor(.cyan)
                                    Text("hPa")
                                        .font(.subheadline.bold()).foregroundColor(.cyan.opacity(0.7))
                                    Text("·")
                                        .font(.subheadline).foregroundColor(.white.opacity(0.3))
                                        .padding(.horizontal, 4)
                                    Text(String(format:"%.2f", mon.currentPressure * 0.02953))
                                        .font(.title2.bold().monospaced()).foregroundColor(.cyan)
                                    Text("inHg")
                                        .font(.subheadline.bold()).foregroundColor(.cyan.opacity(0.7))
                                }
                            }
                            // Station Pressure
                            HStack {
                                VStack(alignment:.leading, spacing:2) {
                                    Text("Station Pressure")
                                        .font(.caption).foregroundColor(.white.opacity(0.5))
                                    Text(String(format:"%.2f hPa", mon.stationPressure))
                                        .font(.subheadline.bold().monospaced()).foregroundColor(.cyan.opacity(0.8))
                                }
                                Spacer()
                                Text("Raw · not altitude corrected")
                                    .font(.caption2).foregroundColor(.white.opacity(0.3))
                            }
                        }
                        .padding(16).background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius:14))

                        VStack(alignment:.leading, spacing:10) {
                            Text("What This Network Measures")
                                .font(.headline).foregroundColor(.white)
                            EDCard(i:"cloud.bolt.rain.fill", c:.blue,
                                t:"Weather Fronts",
                                d:"Pressure changes from many phones can fill gaps between fixed weather stations. Accuracy is being validated against NOAA stations in the pilot.")

                            EDCard(i:"waveform", c:.purple,
                                t:"Acoustic Events",
                                d:"Loud events flagged from sound level only, while the app is open. No audio is ever recorded or transmitted.")
                            EDCard(i:"figure.mind.and.body", c:.cyan,
                                t:"Community Wellness",
                                d:"Experimental and optional. A wellness score computed on your phone from activity, sleep and sound level. Not used for weather research.")
                            EDCard(i:"heart.text.square.fill", c:.red,
                                t:"Population Health Signals",
                                d:"Experimental research idea, not an active feature: whether aggregate health deviations could signal illness spread. No individual health data is transmitted.")
                            EDCard(i:"globe.americas.fill", c:.green,
                                t:"Research Vision",
                                d:"A global iPhone sensor network could achieve sub-kilometer atmospheric resolution in cities. WorldPulse is validating the calibration methodology to make that possible, starting with a 10-device pilot compared against NOAA weather stations.")
                        }

                        let visibleEvents = mon.recentEvents
                            .filter { $0.eventType != .seismicTremor }
                        if !visibleEvents.isEmpty {
                            VStack(alignment:.leading, spacing:8) {
                                Text("Recent Detections")
                                    .font(.headline).foregroundColor(.white)
                                ForEach(visibleEvents.prefix(10)) { e in ERow(e:e) }
                            }
                        } else {
                            VStack(spacing:8) {
                                Image(systemName:"sensor.tag.radiowaves.forward")
                                    .font(.system(size:40))
                                    .foregroundColor(.white.opacity(0.2))
                                Text(mon.isMonitoring ?
                                    "Monitoring active — listening for anomalies" :
                                    "Starting environmental monitoring...")
                                    .font(.subheadline)
                                    .foregroundColor(.white.opacity(0.4))
                                    .multilineTextAlignment(.center)
                                if mon.isMonitoring {
                                    HStack(spacing:6) {
                                        Circle().fill(Color.green).frame(width:8, height:8)
                                        Text("Barometric · Acoustic")
                                            .font(.caption).foregroundColor(.green.opacity(0.8))
                                    }
                                }
                            }
                            .frame(maxWidth:.infinity).padding(30)
                            .background(Color.white.opacity(0.03))
                            .clipShape(RoundedRectangle(cornerRadius:14))
                        }
                    }.padding(16)
                }
            }
            .navigationTitle("Environment")
            .id(mon.recentEvents.count)
            .onAppear {
                mon.objectWillChange.send()
            }
            // Was a 1-second forced redraw that also ran while the app was
            // alive in the background. Values are @Published, so this is only
            // a gentle refresh for relative times — and only when visible.
            .onReceive(Timer.publish(every:5, on:.main, in:.common)
                .autoconnect()) { _ in
                guard scenePhase == .active else { return }
                mon.objectWillChange.send()
            }
            .navigationBarTitleDisplayMode(.large)
            .onChange(of: so.currentCell) { cell in
                if let cell = cell {
                    EnvironmentalMonitor.shared.updateCell(cell)
                }
            }
            .onDisappear { /* sensors managed by SensorOrchestrator */ }
        }
    }

    // MARK: - Status Banner
    private var statusBanner: some View {
        HStack(spacing:12) {
            ZStack {
                Circle()
                    .fill(mon.isMonitoring ?
                        Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                    .frame(width:44, height:44)
                Image(systemName: mon.isMonitoring ?
                    "antenna.radiowaves.left.and.right" :
                    "antenna.radiowaves.left.and.right.slash")
                    .foregroundColor(mon.isMonitoring ? .green : .orange)
                    .font(.headline)
            }
            VStack(alignment:.leading, spacing:4) {
                Text(mon.isMonitoring ? "Monitoring Active" : "Monitoring Starting")
                    .font(.headline).foregroundColor(.white)
                Text(mon.isMonitoring ?
                    "\(so.activeSensors.sorted().joined(separator:" · "))" :
                    "Waiting for sensors to initialize...")
                    .font(.caption).foregroundColor(.white.opacity(0.6))
            }
            Spacer()
            if mon.isMonitoring {
                VStack(alignment:.trailing, spacing:2) {
                    Text("\(mon.recentEvents.count)")
                        .font(.system(size:20, weight:.bold, design:.rounded))
                        .foregroundColor(.green)
                    Text("events").font(.caption2).foregroundColor(.white.opacity(0.4))
                }
            }
        }
        .padding(14)
        .background(mon.isMonitoring ?
            Color.green.opacity(0.06) : Color.orange.opacity(0.06))
        .overlay(RoundedRectangle(cornerRadius:14)
            .stroke(mon.isMonitoring ?
                Color.green.opacity(0.3) : Color.orange.opacity(0.3), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:14))
    }
}

// MARK: - Supporting Views

struct EGauge: View {
    let t:String; let v:String; let u:String; let i:String; let c:Color; let f:Double
    var context: String = ""
    var body: some View {
        VStack(spacing:6) {
            Image(systemName:i).font(.title3).foregroundColor(c)
            Text(v).font(.system(size:11, weight:.bold, design:.monospaced)).foregroundColor(.white)
            Text(u).font(.caption2).foregroundColor(.white.opacity(0.5))
            if !context.isEmpty {
                Text(context)
                    .font(.system(size:9, weight:.medium))
                    .foregroundColor(c.opacity(0.9))
                    .padding(.horizontal,6).padding(.vertical,2)
                    .background(c.opacity(0.15))
                    .clipShape(Capsule())
            }
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:3)
                        .fill(Color.white.opacity(0.1)).frame(height:5)
                    RoundedRectangle(cornerRadius:3).fill(c)
                        .frame(width:g.size.width*max(0,min(1,f)), height:5)
                }
            }.frame(height:5)
            Text(t).font(.caption2).foregroundColor(.white.opacity(0.5))
        }
        .padding(12).frame(maxWidth:.infinity)
        .background(c.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(c.opacity(0.3), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}

struct EDCard: View {
    let i:String; let c:Color; let t:String; let d:String
    var body: some View {
        HStack(alignment:.top, spacing:14) {
            ZStack {
                Circle().fill(c.opacity(0.15)).frame(width:44, height:44)
                Image(systemName:i).foregroundColor(c).font(.headline)
            }
            VStack(alignment:.leading, spacing:6) {
                Text(t)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .fixedSize(horizontal:false, vertical:true)
                Text(d)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.65))
                    .lineSpacing(3)
                    .fixedSize(horizontal:false, vertical:true)
            }
            .frame(maxWidth:.infinity, alignment:.leading)
        }
        .padding(16)
        .frame(maxWidth:.infinity, minHeight:80)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(c.opacity(0.25), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}

struct ERow: View {
    let e: EnvReading
    var c: Color {
        switch e.eventType {
        case .barometricDrop, .weatherFront: return .blue
        case .barometricSpike:               return .green
        case .seismicTremor:                 return .orange
        case .acousticImpact:                return .red
        }
    }
    var body: some View {
        HStack(spacing:12) {
            ZStack {
                Circle().fill(c.opacity(0.15)).frame(width:38, height:38)
                Image(systemName:e.eventType.icon).foregroundColor(c).font(.caption)
            }
            VStack(alignment:.leading, spacing:2) {
                Text(e.eventType.label).font(.caption.bold()).foregroundColor(.white)
                HStack(spacing:6) {
                    Text(e.formatted).font(.caption.monospaced()).foregroundColor(c)
                    Text("·").foregroundColor(.white.opacity(0.3))
                    Text(e.timestamp, style:.relative)
                        .font(.caption).foregroundColor(.white.opacity(0.4))
                }
            }
            Spacer()
            Text("\(Int(e.confidence*100))%").font(.caption2.bold()).foregroundColor(c)
        }
        .padding(10).background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius:10))
    }
}
