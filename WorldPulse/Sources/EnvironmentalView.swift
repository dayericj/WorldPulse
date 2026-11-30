import SwiftUI

struct EnvironmentalView: View {
    @StateObject private var mon = EnvironmentalMonitor.shared
    @EnvironmentObject var so: SensorOrchestrator
    var tc: Color { mon.pressureTrend=="Falling" ? .orange : mon.pressureTrend=="Rising" ? .green : .blue }
    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:16) {
                        HStack(spacing:12) {
                            EGauge(t:"Pressure",v:String(format:"%.1f",mon.currentPressure),u:"hPa",i:"barometer",c:.cyan,f:max(0,min(1,(mon.currentPressure-950)/100)))
                            EGauge(t:"Seismic",v:String(format:"%.4f",mon.seismicLevel),u:"g",i:"waveform.path",c:.orange,f:min(1,mon.seismicLevel*10))
                            EGauge(t:"Acoustic",v:String(format:"%.0f%%",mon.acousticLevel*100),u:"level",i:"waveform",c:.purple,f:mon.acousticLevel)
                        }
                        HStack(spacing:14) {
                            Image(systemName:"cloud.fill").font(.title2).foregroundColor(.cyan)
                            VStack(alignment:.leading,spacing:4) {
                                Text("Pressure Trend").font(.headline).foregroundColor(.white)
                                Text(mon.pressureTrend).font(.subheadline.bold()).foregroundColor(tc)
                            }
                            Spacer()
                            Text(String(format:"%.2f hPa",mon.currentPressure)).font(.title3.bold().monospaced()).foregroundColor(.cyan)
                        }.padding(16).background(Color.white.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:14))
                        VStack(alignment:.leading,spacing:10) {
                            Text("What This Network Detects").font(.headline).foregroundColor(.white)
                            EDCard(i:"cloud.bolt.rain.fill",c:.blue,t:"Weather Fronts",d:"Pressure drops >1.5 hPa/hr signal storms 2-6 hours early. 10,000x denser than any weather station network ever built.")
                            EDCard(i:"waveform.path",c:.orange,t:"Seismic Activity",d:"Synchronized accelerometer spikes across thousands of devices identify tremors impossible with traditional seismographs.")
                            EDCard(i:"waveform",c:.purple,t:"Acoustic Events",d:"Explosions and sonic booms detected via level analysis. No audio is ever recorded, stored, or transmitted.")
                            EDCard(i:"globe.americas.fill",c:.green,t:"World\'s Densest Sensor Grid",d:"1.5B iPhones = one sensor every 15m in cities. Denser than any monitoring network ever deployed on Earth.")
                        }
                        if !mon.recentEvents.isEmpty {
                            VStack(alignment:.leading,spacing:8) {
                                Text("Recent Detections").font(.headline).foregroundColor(.white)
                                ForEach(mon.recentEvents.prefix(10)) { e in ERow(e:e) }
                            }
                        } else {
                            VStack(spacing:8) {
                                Image(systemName:"sensor.tag.radiowaves.forward").font(.system(size:40)).foregroundColor(.white.opacity(0.2))
                                Text("Monitoring active — no anomalies").font(.subheadline).foregroundColor(.white.opacity(0.4))
                            }.frame(maxWidth:.infinity).padding(30).background(Color.white.opacity(0.03)).clipShape(RoundedRectangle(cornerRadius:14))
                        }
                    }.padding(16)
                }
            }
            .navigationTitle("Environmental Network")
            .onAppear { if let c = so.currentCell { mon.startMonitoring(cell:c) } }
            .onDisappear { mon.stop() }
        }
    }
}
struct EGauge: View {
    let t:String; let v:String; let u:String; let i:String; let c:Color; let f:Double
    var body: some View {
        VStack(spacing:6) {
            Image(systemName:i).font(.title3).foregroundColor(c)
            Text(v).font(.system(size:11,weight:.bold,design:.monospaced)).foregroundColor(.white)
            Text(u).font(.caption2).foregroundColor(.white.opacity(0.5))
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:3).fill(Color.white.opacity(0.1)).frame(height:5)
                    RoundedRectangle(cornerRadius:3).fill(c).frame(width:g.size.width*max(0,min(1,f)),height:5)
                }
            }.frame(height:5)
            Text(t).font(.caption2).foregroundColor(.white.opacity(0.5))
        }.padding(12).frame(maxWidth:.infinity)
        .background(c.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(c.opacity(0.3),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}
struct EDCard: View {
    let i:String; let c:Color; let t:String; let d:String
    var body: some View {
        HStack(alignment:.top,spacing:14) {
            ZStack { Circle().fill(c.opacity(0.15)).frame(width:44,height:44); Image(systemName:i).foregroundColor(c).font(.headline) }
            VStack(alignment:.leading,spacing:4) {
                Text(t).font(.subheadline.bold()).foregroundColor(.white)
                Text(d).font(.caption).foregroundColor(.white.opacity(0.65)).lineSpacing(2)
            }
        }.padding(14).background(Color.white.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:12))
    }
}
struct ERow: View {
    let e: EnvReading
    var c: Color { switch e.eventType { case .barometricDrop,.weatherFront: return .blue; case .barometricSpike: return .green; case .seismicTremor: return .orange; case .acousticImpact: return .red } }
    var body: some View {
        HStack(spacing:12) {
            ZStack { Circle().fill(c.opacity(0.15)).frame(width:38,height:38); Image(systemName:e.eventType.icon).foregroundColor(c).font(.caption) }
            VStack(alignment:.leading,spacing:2) {
                Text(e.eventType.label).font(.caption.bold()).foregroundColor(.white)
                HStack(spacing:6) {
                    Text(e.formatted).font(.caption.monospaced()).foregroundColor(c)
                    Text("·").foregroundColor(.white.opacity(0.3))
                    Text(e.timestamp,style:.relative).font(.caption).foregroundColor(.white.opacity(0.4))
                }
            }
            Spacer()
            Text("\(Int(e.confidence*100))%").font(.caption2.bold()).foregroundColor(c)
        }.padding(10).background(Color.white.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:10))
    }
}