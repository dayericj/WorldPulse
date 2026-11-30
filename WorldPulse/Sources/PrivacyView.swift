import SwiftUI

struct PrivacyView: View {
    @EnvironmentObject var cm: ConsentManager
    @State private var showDel = false
    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                List {
                    Section {
                        HStack(spacing:14) {
                            Image(systemName:"lock.shield.fill").font(.largeTitle).foregroundColor(.green)
                            VStack(alignment:.leading,spacing:4) {
                                Text("Zero PII Architecture").font(.headline).foregroundColor(.white)
                                Text("No personal data leaves your device. Only anonymized grid-cell aggregates transmitted.").font(.caption).foregroundColor(.white.opacity(0.6))
                            }
                        }.padding(4)
                    }.listRowBackground(Color.green.opacity(0.08))
                    Section("Sensor Permissions") {
                        ForEach(ConsentCategory.allCases, id: \.self) { cat in
                            HStack {
                                Toggle("", isOn: Binding(get:{cm.isConsented(cat)},set:{cm.setConsent($0,for:cat)}))
                                    .toggleStyle(SwitchToggleStyle(tint:.cyan)).labelsHidden()
                                VStack(alignment:.leading,spacing:2) {
                                    Text(cat.title).font(.subheadline).foregroundColor(.white)
                                    Text(cat.detail).font(.caption).foregroundColor(.white.opacity(0.5)).lineLimit(1)
                                }
                            }
                        }
                    }.listRowBackground(Color.white.opacity(0.06))
                    Section("Your Rights") {
                        Button(role:.destructive){showDel=true} label:{Label("Delete All My Data",systemImage:"trash.fill")}
                    }.listRowBackground(Color.white.opacity(0.06))
                }.listStyle(.insetGrouped).scrollContentBackground(.hidden)
            }
            .navigationTitle("Privacy")
            .confirmationDialog("Delete all data?",isPresented:$showDel,titleVisibility:.visible) {
                Button("Delete Everything",role:.destructive){cm.revokeAll()}
                Button("Cancel",role:.cancel){}
            }
        }
    }
}