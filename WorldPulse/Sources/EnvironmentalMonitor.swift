import Foundation
import CoreMotion
import AVFoundation
import Combine

@MainActor
class EnvironmentalMonitor: ObservableObject {
    static let shared = EnvironmentalMonitor()
    @Published var recentEvents: [EnvReading] = []
    @Published var currentPressure: Double = 1013.25
    @Published var pressureTrend: String = "Stable"
    @Published var seismicLevel: Double = 0.0
    @Published var acousticLevel: Double = 0.0
    @Published var isMonitoring = false
    private let alt = CMAltimeter()
    private let mm = CMMotionManager()
    private var ae: AVAudioEngine?
    private var ph: [Double] = []
    private var cell: GridCell?
    private let eps = 0.1

    func startMonitoring(cell: GridCell) {
        self.cell = cell; isMonitoring = true
        startBaro(); startSeis(); startAcou()
    }
    func stop() {
        alt.stopRelativeAltitudeUpdates()
        mm.stopDeviceMotionUpdates()
        ae?.stop(); isMonitoring = false
    }
    private func startBaro() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }
        alt.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
            guard let d = d else { return }
            let h = d.pressure.doubleValue * 10.0
            Task { @MainActor [weak self] in self?.processBaro(h) }
        }
    }
    private func processBaro(_ h: Double) {
        currentPressure = h; ph.append(h)
        if ph.count > 30 { ph.removeFirst() }
        guard ph.count >= 5, let c = cell else { return }
        let t = (ph.last ?? h) - (ph.first ?? h)
        pressureTrend = t < -0.5 ? "Falling" : t > 0.5 ? "Rising" : "Stable"
        if abs(t) > 1.5 {
            rec(EnvReading(id: .init(), timestamp: .init(),
                eventType: t < 0 ? .barometricDrop : .barometricSpike,
                magnitude: min(1.0, abs(t)/5.0), rawValue: h,
                unit: "hPa", gridCell: c, confidence: 0.85))
        }
    }
    private func startSeis() {
        guard mm.isDeviceMotionAvailable else { return }
        mm.deviceMotionUpdateInterval = 0.01
        var base = (x: 0.0, y: 0.0, z: 0.0); var n = 0
        mm.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let m = m else { return }
            let ax = m.userAcceleration.x, ay = m.userAcceleration.y, az = m.userAcceleration.z
            if n < 100 { base = (base.x+ax/100, base.y+ay/100, base.z+az/100); n += 1; return }
            let mag = sqrt(pow(ax-base.x,2) + pow(ay-base.y,2) + pow(az-base.z,2))
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.seismicLevel = mag
                if mag > 0.08, let c = self.cell {
                    self.rec(EnvReading(id: .init(), timestamp: .init(),
                        eventType: .seismicTremor,
                        magnitude: min(1.0, mag/0.5), rawValue: mag,
                        unit: "g", gridCell: c, confidence: min(1.0, mag/0.2)))
                }
            }
        }
    }
    private func startAcou() {
        try? AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let e = AVAudioEngine(); ae = e
        let inp = e.inputNode; let fmt = inp.outputFormat(forBus: 0)
        inp.installTap(onBus: 0, bufferSize: 4096, format: fmt) { [weak self] b, _ in
            guard let ch = b.floatChannelData?[0] else { return }
            let n = Int(b.frameLength); var s = 0.0
            for i in 0..<n { let v = Double(ch[i]); s += v*v }
            let db = 20.0 * log10(max(sqrt(s/Double(n)), 1e-9))
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.acousticLevel = max(0, min(1, (db+100)/100))
                if db > 75, let c = self.cell {
                    self.rec(EnvReading(id: .init(), timestamp: .init(),
                        eventType: .acousticImpact,
                        magnitude: min(1.0, (db-75)/40), rawValue: db,
                        unit: "dB", gridCell: c, confidence: min(1.0, (db-75)/30)))
                }
            }
        }
        try? e.start()
    }
    private func rec(_ r: EnvReading) {
        if let l = recentEvents.first(where: { $0.eventType == r.eventType }),
           Date().timeIntervalSince(l.timestamp) < 5 { return }
        recentEvents.insert(r, at: 0)
        if recentEvents.count > 50 { recentEvents.removeLast() }
        Task { await UploadService.shared.upload([SensorReading(
            id: r.id, timestamp: r.timestamp, sensorType: r.eventType.rawValue,
            gridCell: r.gridCell, value: r.magnitude, confidence: r.confidence)]) }
    }
    private func noise(_ v: Double) -> Double {
        let b = 1.0/eps; let u = Double.random(in: -0.499..<0.499)
        return v + (-b * (u >= 0 ? 1.0 : -1.0) * log(1.0 - 2.0*abs(u)))
    }
}