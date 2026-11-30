import Foundation
import CoreLocation
import CoreMotion
import AVFoundation
import Network
import Combine

final class MotionProcessor: @unchecked Sendable {
    private let mm = CMMotionManager()
    func start(onReading: @escaping @Sendable (Double, Double) -> Void) {
        guard mm.isAccelerometerAvailable else { return }
        mm.accelerometerUpdateInterval = 0.1
        mm.startAccelerometerUpdates(to: .main) { d, _ in
            guard let d = d else { return }
            let x = d.acceleration.x, y = d.acceleration.y, z = d.acceleration.z
            let mag = sqrt(x*x + y*y + z*z)
            if mag > 2.5 { onReading(mag, min(1.0, (mag-2.5)/5.0)) }
        }
    }
    func stop() { mm.stopAccelerometerUpdates() }
}

@MainActor
class SensorOrchestrator: NSObject, ObservableObject {
    static let shared = SensorOrchestrator()
    @Published var activeSensors: Set<String> = []
    @Published var recentReadings: [SensorReading] = []
    @Published var currentCell: GridCell?
    @Published var contributionScore = 0
    private let lm = CLLocationManager()
    private let mp = MotionProcessor()
    private let nm = NWPathMonitor()
    private var ae: AVAudioEngine?
    private var buf: [SensorReading] = []
    private let eps = 0.1
    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyKilometer
        lm.distanceFilter = 500
        nm.pathUpdateHandler = { [weak self] p in
            Task { @MainActor [weak self] in self?.handleNet(p) }
        }
        nm.start(queue: .global(qos: .background))
    }
    func startAll(consents: [ConsentCategory: Bool]) {
        if consents[.locationAggregated] == true {
            lm.requestWhenInUseAuthorization()
            lm.startUpdatingLocation()
            activeSensors.insert("location")
        }
        if consents[.environmentalSensors] == true { startMotion() }
        if consents[.audioAnomaly] == true { startAudio() }
    }
    private func startMotion() {
        mp.start { [weak self] mag, conf in
            Task { @MainActor [weak self] in
                guard let self, let c = self.currentCell else { return }
                self.rec(SensorReading(id: .init(), timestamp: .init(),
                    sensorType: "motion", gridCell: c,
                    value: self.noise(mag), confidence: conf))
            }
        }
        activeSensors.insert("motion")
    }
    private func startAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let e = AVAudioEngine(); ae = e
        let inp = e.inputNode
        let fmt = inp.outputFormat(forBus: 0)
        inp.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] b, _ in
            guard let ch = b.floatChannelData?[0] else { return }
            let n = Int(b.frameLength); var s = 0.0
            for i in 0..<n { let v = Double(ch[i]); s += v*v }
            let db = 20.0 * log10(max(sqrt(s/Double(n)), 1e-9))
            if db > 85 {
                Task { @MainActor [weak self] in
                    guard let self, let c = self.currentCell else { return }
                    self.rec(SensorReading(id: .init(), timestamp: .init(),
                        sensorType: "audio", gridCell: c,
                        value: self.noise(db), confidence: min(1.0, (db-85)/40)))
                }
            }
        }
        try? e.start()
        activeSensors.insert("audio")
    }
    private func handleNet(_ p: NWPath) {
        guard let c = currentCell else { return }
        rec(SensorReading(id: .init(), timestamp: .init(), sensorType: "network",
            gridCell: c, value: p.status == .satisfied ? 1.0 : 0.0, confidence: 0.95))
    }
    private func rec(_ r: SensorReading) {
        buf.append(r); recentReadings.insert(r, at: 0)
        if recentReadings.count > 50 { recentReadings.removeLast() }
        contributionScore += 1
        if buf.count >= 50 { let b = buf; buf = []; Task { await UploadService.shared.upload(b) } }
    }
    private func noise(_ v: Double) -> Double {
        let b = 1.0/eps; let u = Double.random(in: -0.499..<0.499)
        return v + (-b * (u >= 0 ? 1.0 : -1.0) * log(1.0 - 2.0*abs(u)))
    }
}
extension SensorOrchestrator: CLLocationManagerDelegate {
    func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) {
        guard let l = ls.last else { return }
        let c = GridCell(l.coordinate); currentCell = c
        rec(SensorReading(id: .init(), timestamp: .init(), sensorType: "location",
            gridCell: c, value: noise(1.0), confidence: 0.9))
    }
}