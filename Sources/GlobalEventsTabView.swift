import SwiftUI

struct GlobalEventsTabView: View {
    @State private var selectedSection = 0

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05, green:0.07, blue:0.15).ignoresSafeArea()
                VStack(spacing: 0) {
                    Picker("Section", selection: $selectedSection) {
                        Text("Your Events").tag(0)
                        Text("Global Alerts").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red:0.05, green:0.07, blue:0.15))

                    switch selectedSection {
                    case 0: NamedEventFeedView().navigationTitle("")
                    case 1: AlertsView().navigationTitle("")
                    default: NamedEventFeedView().navigationTitle("")
                    }
                }
            }
            .navigationTitle("Global Events")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}
