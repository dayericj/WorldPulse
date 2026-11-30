import SwiftUI

struct NetworkTabView: View {
    @EnvironmentObject var cm: ConsentManager
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    @EnvironmentObject var mon: EnvironmentalMonitor
    @State private var selectedSection = 0

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05, green:0.07, blue:0.15).ignoresSafeArea()
                VStack(spacing: 0) {
                    // Privacy notice — always visible at top
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                        Text("No audio recorded · No location stored · Anonymous grid-cell data only")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Color.green.opacity(0.08))

                    // Section picker
                    Picker("Section", selection: $selectedSection) {
                        Text("Dashboard").tag(0)
                        Text("Environment").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red:0.05, green:0.07, blue:0.15))

                    // Content
                    if selectedSection == 0 {
                        DashboardView()
                    } else {
                        EnvironmentalView()
                    }
                }
            }
            .navigationBarHidden(true)
        }
    }
}
