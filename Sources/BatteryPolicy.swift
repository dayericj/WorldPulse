import Foundation
import UIKit
import Combine

// MARK: - BatteryPolicy
// Central authority for all sensor sampling decisions.
// Every sensor checks this before deciding how often to sample.
// When battery is low or app is backgrounded, all sensors throttle automatically.

@MainActor
class BatteryPolicy: ObservableObject {

    static let shared = BatteryPolicy()

    @Published var currentLevel: BatteryLevel = .normal
    @Published var isCharging: Bool = false
    @Published var isAppActive: Bool = true

    private var cancellables = Set<AnyCancellable>()

    // Sampling rates returned to sensors based on current policy
    var accelerometerHz: Double {
        switch currentLevel {
        case .critical:    return 0      // off entirely
        case .low:         return 2      // 2Hz — enough to catch major events
        case .normal:      return 5      // 5Hz — sufficient for detection, better battery
        case .charging:    return 25     // 25Hz — high quality when plugged in
        }
    }

    var audioSampleDuration: TimeInterval {
        switch currentLevel {
        case .critical: return 0        // off entirely
        case .low:      return 1        // 1 second sample
        case .normal:   return 2        // 2 second sample
        case .charging: return 3        // 3 second sample
        }
    }

    var audioSampleInterval: TimeInterval {
        switch currentLevel {
        case .critical: return 0        // off entirely
        case .low:      return 120      // every 2 minutes
        case .normal:   return 60       // every 60 seconds
        case .charging: return 30       // every 30 seconds
        }
    }

    var alertPollingInterval: TimeInterval {
        switch currentLevel {
        case .critical: return 600      // every 10 minutes
        case .low:      return 300      // every 5 minutes
        case .normal:   return 60       // every 60 seconds
        case .charging: return 30       // every 30 seconds
        }
    }

    var shouldRunCompute: Bool {
        // On real device: only donate compute when charging
        // On simulator: always allow (batteryState returns .unknown)
        let state = UIDevice.current.batteryState
        if state == .unknown {
            // Simulator or battery monitoring unavailable — allow compute
            return true
        }
        return isCharging
    }

    var locationMode: LocationMode {
        switch currentLevel {
        // .continuous = coarse (1 km, Wi-Fi/cell) updates that keep the app
        // running while locked so the barometer keeps sampling.
        case .critical: return .significantOnly   // < 20%: protect battery, accept gaps
        case .low:      return .continuous
        case .normal:   return .continuous
        case .charging: return .continuous
        }
    }

    enum BatteryLevel: String {
        case critical  // < 20%
        case low       // 20-40%
        case normal    // 40-100% unplugged
        case charging  // plugged in any level

        var description: String {
            switch self {
            case .critical: return "Critical — sensors minimal"
            case .low:      return "Low — sensors throttled"
            case .normal:   return "Normal — sensors active"
            case .charging: return "Charging — full resolution"
            }
        }
    }

    enum LocationMode {
        case continuous       // coarse standard updates; app keeps running in background
        case significantOnly  // cell tower — fires on 500m+ movement; app suspended between
    }

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        updateBatteryLevel()
        startMonitoring()
    }

    private func startMonitoring() {
        // Observe battery level changes
        NotificationCenter.default.publisher(
            for: UIDevice.batteryLevelDidChangeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.updateBatteryLevel() }
        .store(in: &cancellables)

        // Observe charging state changes
        NotificationCenter.default.publisher(
            for: UIDevice.batteryStateDidChangeNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.updateBatteryLevel() }
        .store(in: &cancellables)

        // Observe app foreground/background
        NotificationCenter.default.publisher(
            for: UIApplication.didEnterBackgroundNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.isAppActive = false
            self?.updateBatteryLevel()
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.isAppActive = true
            self?.updateBatteryLevel()
        }
        .store(in: &cancellables)
    }

    private func updateBatteryLevel() {
        let device = UIDevice.current
        let level = device.batteryLevel  // -1 if unknown, 0.0-1.0
        let state = device.batteryState

        isCharging = (state == .charging || state == .full)

        if isCharging {
            currentLevel = .charging
        } else if level < 0.20 && level >= 0 {
            currentLevel = .critical
        } else if level < 0.40 && level >= 0 {
            currentLevel = .low
        } else {
            currentLevel = .normal
        }
    }
}
