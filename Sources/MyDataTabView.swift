import SwiftUI

struct MyDataTabView: View {
    @State private var selectedSection = 0

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05, green:0.07, blue:0.15).ignoresSafeArea()
                VStack(spacing: 0) {
                    // Section picker
                    Picker("Section", selection: $selectedSection) {
                        Text("Score").tag(0)
                        Text("Wellness").tag(1)
                        Text("Health").tag(2)
                        Text("Sensors").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red:0.05, green:0.07, blue:0.15))

                    // Content
                    switch selectedSection {
                    case 0: ScoreView().navigationTitle("")
                    case 1: WellnessView().navigationTitle("")
                    case 2: HealthView().navigationTitle("")
                    case 3: SensorsView().navigationTitle("")
                    default: ScoreView().navigationTitle("")
                    }
                }
            }
            .navigationTitle("My Data")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
