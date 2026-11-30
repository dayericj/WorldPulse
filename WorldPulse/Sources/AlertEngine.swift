import Foundation
import Combine

@MainActor
class AlertEngine: ObservableObject {
    static let shared = AlertEngine()
    @Published var alerts: [WPAlert] = []
    init() { Task { await fetch() } }
    func fetch() async {
        alerts = [
            WPAlert(id: .init(), timestamp: Date().addingTimeInterval(-600),
                title: "Seismic Anomaly — Pacific Northwest",
                detail: "847 devices detected synchronized ground vibration. Est. M3.2.",
                type: "seismic", severity: "medium",
                regions: ["Seattle", "Tacoma"], deviceCount: 847, confidence: 0.78),
            WPAlert(id: .init(), timestamp: Date().addingTimeInterval(-3200),
                title: "Health Trend — Northeast India",
                detail: "12,400 devices show respiratory stress. 3-week early signal.",
                type: "health", severity: "high",
                regions: ["Assam"], deviceCount: 12400, confidence: 0.71),
            WPAlert(id: .init(), timestamp: Date().addingTimeInterval(-7800),
                title: "Network Degradation — Sao Paulo",
                detail: "3,200 devices report 67% signal quality drop.",
                type: "network", severity: "medium",
                regions: ["Sao Paulo"], deviceCount: 3200, confidence: 0.92),
        ]
    }
    func dismiss(_ a: WPAlert) { alerts.removeAll { $0.id == a.id } }
}