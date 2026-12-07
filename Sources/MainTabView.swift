import SwiftUI

// Pilot app: three tabs. The old tabs (Planet, My Data, Global Events, Cities)
// were removed in build 12; they live in git history before branch `cleanup`.
struct MainTabView: View {
    @EnvironmentObject var cm: ConsentManager
    @EnvironmentObject var so: SensorOrchestrator

    var body: some View {
        TabView {
            NowView()
                .tabItem { Label("Now", systemImage: "dot.radiowaves.left.and.right") }

            PressureView()
                .tabItem { Label("Pressure", systemImage: "barometer") }

            PrivacyView()
                .tabItem { Label("Privacy", systemImage: "lock.shield.fill") }
        }
        .tint(.cyan)
        .preferredColorScheme(.dark)
        .onAppear { so.startAll(consents: cm.consents) }
    }
}
