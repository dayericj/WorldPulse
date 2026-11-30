import SwiftUI

struct AlertsView: View {
    @EnvironmentObject var ae: AlertEngine
    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                if ae.alerts.isEmpty {
                    VStack(spacing:16) {
                        Image(systemName:"checkmark.shield.fill").font(.system(size:60)).foregroundColor(.green)
                        Text("All Clear").font(.title2.bold()).foregroundColor(.white)
                        Text("No active global signals.").foregroundColor(.white.opacity(0.5))
                    }
                } else {
                    List {
                        ForEach(ae.alerts) { a in
                            AlertCard(a:a)
                                .listRowBackground(Color.white.opacity(0.05))
                                .listRowSeparator(.hidden)
                                .swipeActions { Button("Dismiss",role:.destructive){ae.dismiss(a)} }
                        }
                    }.listStyle(.insetGrouped).scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Global Alerts")
            .refreshable { await ae.fetch() }
        }
    }
}
struct AlertCard: View {
    let a: WPAlert
    @State private var exp = false
    var c: Color { a.severity=="critical" ? .red : a.severity=="high" ? .orange : a.severity=="medium" ? .yellow : .blue }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(a.severity.uppercased()).font(.caption2.bold()).foregroundColor(c)
                    .padding(.horizontal,8).padding(.vertical,3).background(c.opacity(0.15)).clipShape(Capsule())
                Spacer()
                Text(a.timeAgo).font(.caption).foregroundColor(.white.opacity(0.4))
            }
            Text(a.title).font(.subheadline.bold()).foregroundColor(.white)
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:3).fill(Color.white.opacity(0.1)).frame(height:5)
                    RoundedRectangle(cornerRadius:3).fill(c).frame(width:g.size.width*a.confidence,height:5)
                }
            }.frame(height:5)
            if exp {
                Text(a.detail).font(.subheadline).foregroundColor(.white.opacity(0.75))
                Label("\(a.deviceCount) devices",systemImage:"iphone").font(.caption).foregroundColor(.cyan)
            }
            Button(exp ? "Less ▲" : "More ▼") { withAnimation { exp.toggle() } }
                .font(.caption.bold()).foregroundColor(.cyan)
        }.padding(16)
    }
}