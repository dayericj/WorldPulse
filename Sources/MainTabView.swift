import SwiftUI

// Pilot app: three tabs. The previous tabs (Planet, My Data, Global Events,
// Cities) are no longer shown; their code is kept until it moves to a branch.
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
