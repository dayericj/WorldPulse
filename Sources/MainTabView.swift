import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var cm: ConsentManager
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    @StateObject private var feed = NamedEventFeedManager.shared

    var body: some View {
        TabView {
            NetworkTabView()
                .tabItem { Label("Planet", systemImage:"globe.americas.fill") }
                .badge(ae.alerts.filter {
                    $0.severity == "high" || $0.severity == "critical"
                }.count)

            MyDataTabView()
                .tabItem { Label("My Data", systemImage:"waveform.path.ecg") }

            GlobalEventsTabView()
                .tabItem { Label("Global Events", systemImage:"antenna.radiowaves.left.and.right") }
                .badge(feed.unreadCount)

            CommunityScoreView()
                .tabItem { Label("Cities", systemImage:"building.2.fill") }

            PrivacyView()
                .tabItem { Label("Privacy", systemImage:"lock.shield.fill") }
        }
        .tint(.cyan)
        .onAppear { so.startAll(consents: cm.consents) }
    }
}
