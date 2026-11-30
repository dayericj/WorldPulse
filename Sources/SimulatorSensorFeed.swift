#if targetEnvironment(simulator)

import Foundation
import UIKit

@MainActor
class SimulatorSensorFeed {

    static let shared = SimulatorSensorFeed()
    private var feedTask: Task<Void, Never>?
    private var tick = 0
    private var pendingReadings: [SensorReading] = []

    func start(orchestrator: SensorOrchestrator) {
        feedTask?.cancel()
        
        // Set default cell immediately
        if orchestrator.currentCell == nil {
            orchestrator.currentCell = GridCell(
                .init(latitude: 37.3382, longitude: -121.8863))
        }

        feedTask = Task { @MainActor in
            while !Task.isCancelled {
                tick += 1
                guard let cell = orchestrator.currentCell else {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }

                let token = worldPulseDeviceToken()
                let battery = Double(UIDevice.current.batteryLevel)
                let charging = UIDevice.current.batteryState == .charging
                let iosVer = UIDevice.current.systemVersion
                let appVer = Bundle.main.infoDictionary?[
                    "CFBundleShortVersionString"] as? String ?? "1.0"

                // Build enriched reading helper
                func makeReading(_ type: String, _ value: Double,
                                 _ conf: Double, _ evtType: String = "") -> SensorReading {
                    var r = SensorReading(
                        id: .init(), timestamp: Date(),
                        sensorType: type, gridCell: cell,
                        value: value, confidence: conf)
                    r.deviceIdToken       = token
                    r.batteryLevel        = battery
                    r.isCharging          = charging
                    r.iosVersion          = iosVer
                    r.appVersion          = appVer
                    r.privacyEpsilon      = 1.0
                    r.anonymizationVersion = "v1"
                    r.gridResolutionKm    = 5.0
                    r.locationMethod      = "significant"
                    r.eventTriggered      = !evtType.isEmpty
                    r.eventType           = evtType
                    return r
                }

                // Location every 5 ticks
                if tick % 5 == 0 {
                    let r = makeReading("location", 1.0, 0.9)
                    orchestrator.injectReading(r)
                    pendingReadings.append(r)
                }

                // Motion every tick — realistic at-rest noise
                let motionVal = Double.random(in: 0.0...0.015)
                let motionR = makeReading("motion", motionVal, 0.85)
                orchestrator.injectReading(motionR)
                pendingReadings.append(motionR)

                // Network every 6 ticks
                if tick % 6 == 0 {
                    let r = makeReading("network", 1.0, 0.95)
                    orchestrator.injectReading(r)
                    pendingReadings.append(r)
                }

                // Barometric every 8 ticks
                if tick % 8 == 0 {
                    let pressure = 1013.25 + Double.random(in: -2...2)
                    let normalized = pressure / 1100.0
                    let r = makeReading("barometric", normalized, 0.88)
                    orchestrator.injectReading(r)
                    pendingReadings.append(r)
                }

                // Audio every 10 ticks
                if tick % 10 == 0 {
                    let audioVal = Double.random(in: 0.0...0.05)
                    let r = makeReading("audio", audioVal, 0.82)
                    orchestrator.injectReading(r)
                    pendingReadings.append(r)
                }

                // Compute every 12 ticks
                if tick % 12 == 0 {
                    let r = makeReading("compute", 0.7, 0.9)
                    orchestrator.injectReading(r)
                    pendingReadings.append(r)
                }

                // Simulate occasional seismic event every 20 ticks
                if tick % 20 == 0 {
                    let mag = Double.random(in: 0.08...0.15)
                    let r = makeReading("motion", mag, 0.81, "seismic_tremor")
                    orchestrator.injectReading(r)
                    pendingReadings.append(r)
                }

                // Flush directly to UploadService every 5 ticks
                if pendingReadings.count >= 5 {
                    let batch = pendingReadings
                    pendingReadings = []
                    Task { await UploadService.shared.upload(batch) }
                                    }

                // 5 second tick
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func stop() {
        feedTask?.cancel()
        feedTask = nil
    }
}

#endif
