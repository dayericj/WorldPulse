import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var cm: ConsentManager
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "globe.americas.fill") }
            EnvironmentalView()
                .tabItem { Label("Environment", systemImage: "barometer") }
            AlertsView()
                .tabItem { Label("Alerts", systemImage: "exclamationmark.triangle.fill") }
                .badge(ae.alerts.filter { $0.severity == "high" || $0.severity == "critical" }.count)
            SensorsView()
                .tabItem { Label("Sensors", systemImage: "waveform.path.ecg") }
            PrivacyView()
                .tabItem { Label("Privacy", systemImage: "lock.shield.fill") }
        }
        .tint(.cyan)
        .onAppear { so.startAll(consents: cm.consents) }
    }
}