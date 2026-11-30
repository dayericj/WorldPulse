import SwiftUI

struct AlertsView: View {
    @EnvironmentObject var ae: AlertEngine
    @State private var selectedAlert: WPAlert?
    @State private var selectedType: String = "all"
    @State private var selectedSeverity: String = "all"
    @State private var searchText: String = ""

    private let typeFilters = [
        "all","seismic","weather","health",
        "wellness","network","acoustic","environmental"]
    private let severityFilters = ["all","critical","high","medium","low"]

    var filtered: [WPAlert] {
        ae.alerts.filter { a in
            let typeOK = selectedType == "all" || a.type == selectedType
            let sevOK  = selectedSeverity == "all" || a.severity == selectedSeverity
            let searchOK = searchText.isEmpty
                || a.title.localizedCaseInsensitiveContains(searchText)
                || a.regions.joined(separator:" ")
                   .localizedCaseInsensitiveContains(searchText)
            return typeOK && sevOK && searchOK
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                VStack(spacing:0) {
                    statusBar
                    filterBar
                    if filtered.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            LazyVStack(spacing:12) {
                                ForEach(filtered) { alert in
                                    AlertCard(a:alert)
                                        .padding(.horizontal,16)
                                        .onTapGesture { selectedAlert = alert }
                                        .contextMenu {
                                            Button(role:.destructive) {
                                                ae.dismiss(alert)
                                            } label: {
                                                Label("Dismiss",
                                                      systemImage:"xmark.circle")
                                            }
                                        }
                                }
                            }
                            .padding(.vertical,8)

                            // Pull to refresh spacer
                            Color.clear.frame(height:1)
                        }
                        .refreshable { await ae.fetch() }
                        .searchable(text:$searchText,
                                    prompt:"Search alerts, regions...")
                    }
                }
            }
            .navigationTitle("Global Alerts")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    if ae.isRefreshing {
                        ProgressView().tint(.cyan).scaleEffect(0.8)
                    } else {
                        Button {
                            Task { await ae.fetch() }
                        } label: {
                            Image(systemName:"arrow.clockwise")
                                .foregroundColor(.cyan)
                        }
                    }
                }
            }
            .sheet(item:$selectedAlert) { alert in
                AlertDetailSheet(alert:alert)
            }
        }
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        HStack(spacing:10) {
            HStack(spacing:5) {
                Circle()
                    .fill(filtered.isEmpty ? Color.gray : Color.green)
                    .frame(width:7,height:7)
                Text(filtered.isEmpty ?
                    "No active signals" :
                    filtered.count == 1 ? "1 signal" : "\(filtered.count) signals")
                    .font(.caption.bold())
                    .foregroundColor(filtered.isEmpty ?
                        .white.opacity(0.4) : .green)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:1) {
                Text("Updated")
                    .font(.caption2).foregroundColor(.white.opacity(0.35))
                Text(ae.lastRefreshed,style:.relative)
                    .font(.caption2).foregroundColor(.white.opacity(0.5))
            }
        }
        .padding(.horizontal,16).padding(.vertical,8)
        .background(Color.white.opacity(0.03))
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        VStack(spacing:0) {
            // Type chips
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:8) {
                    ForEach(typeFilters,id:\.self) { t in
                        FilterChip(
                            label: t=="all" ? "All" : t.capitalized,
                            icon: typeIcon(t),
                            isSelected: selectedType==t,
                            color: typeColor(t)
                        ) { selectedType = t }
                    }
                }.padding(.horizontal,16).padding(.vertical,8)
            }
            Divider().background(Color.white.opacity(0.08))
            // Severity chips
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:8) {
                    ForEach(severityFilters,id:\.self) { s in
                        FilterChip(
                            label: s=="all" ? "All Severity" : s.capitalized,
                            icon: severityIcon(s),
                            isSelected: selectedSeverity==s,
                            color: severityColor(s)
                        ) { selectedSeverity = s }
                    }
                }.padding(.horizontal,16).padding(.vertical,6)
            }
            // Active filter summary
            if selectedType != "all" || selectedSeverity != "all"
               || !searchText.isEmpty {
                HStack(spacing:8) {
                    Image(systemName:"line.3.horizontal.decrease.circle.fill")
                        .foregroundColor(.cyan).font(.caption)
                    Text("Showing \(filtered.count) of \(ae.alerts.count) alerts")
                        .font(.caption).foregroundColor(.white.opacity(0.6))
                    Spacer()
                    Button("Clear all") {
                        selectedType="all"; selectedSeverity="all"; searchText=""
                    }
                    .font(.caption.bold()).foregroundColor(.cyan)
                }
                .padding(.horizontal,16).padding(.vertical,6)
                .background(Color.cyan.opacity(0.05))
            }
            Divider().background(Color.white.opacity(0.08))
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing:16) {
            Spacer()
            Image(systemName: selectedType=="all" && selectedSeverity=="all"
                && searchText.isEmpty ? "checkmark.shield.fill" : "magnifyingglass")
                .font(.system(size:52))
                .foregroundColor(selectedType=="all" && selectedSeverity=="all"
                    && searchText.isEmpty ? .green : .white.opacity(0.3))
            Text(selectedType=="all" && selectedSeverity=="all"
                && searchText.isEmpty ? "All Clear" : "No Matches")
                .font(.title2.bold()).foregroundColor(.white)
            Text(selectedType=="all" && selectedSeverity=="all"
                && searchText.isEmpty ?
                "No active global signals." : "Try different filters.")
                .font(.subheadline).foregroundColor(.white.opacity(0.5))
            if selectedType != "all" || selectedSeverity != "all" {
                Button("Clear Filters") {
                    selectedType="all"; selectedSeverity="all"
                }
                .foregroundColor(.cyan)
                .padding(.horizontal,20).padding(.vertical,10)
                .background(Color.cyan.opacity(0.15))
                .clipShape(Capsule())
            }
            Spacer()
        }.frame(maxWidth:.infinity)
    }

    // MARK: - Helpers

    private func typeIcon(_ t: String) -> String {
        switch t {
        case "seismic":       return "waveform.path.ecg"
        case "weather":       return "cloud.bolt.rain"
        case "health":        return "heart.text.square"
        case "wellness":      return "figure.mind.and.body"
        case "network":       return "antenna.radiowaves.left.and.right"
        case "acoustic":      return "waveform"
        case "environmental": return "leaf"
        default:              return "square.grid.2x2"
        }
    }

    private func typeColor(_ t: String) -> Color {
        switch t {
        case "seismic":       return .orange
        case "weather":       return .blue
        case "health":        return .red
        case "wellness":      return .cyan
        case "network":       return .yellow
        case "acoustic":      return .purple
        case "environmental": return .green
        default:              return .white
        }
    }

    private func severityIcon(_ s: String) -> String {
        switch s {
        case "critical": return "exclamationmark.3"
        case "high":     return "exclamationmark.2"
        case "medium":   return "exclamationmark"
        case "low":      return "info.circle"
        default:         return "line.3.horizontal.decrease"
        }
    }

    private func severityColor(_ s: String) -> Color {
        switch s {
        case "critical": return .red
        case "high":     return .orange
        case "medium":   return .yellow
        case "low":      return .blue
        default:         return .white
        }
    }
}

// MARK: - Filter Chip

struct FilterChip: View {
    let label:String; let icon:String
    let isSelected:Bool; let color:Color
    let action:()->Void

    var body: some View {
        Button(action:action) {
            HStack(spacing:5) {
                Image(systemName:icon).font(.system(size:10))
                Text(label).font(.caption.bold())
            }
            .foregroundColor(isSelected ? color : .white.opacity(0.5))
            .padding(.horizontal,12).padding(.vertical,6)
            .background(isSelected ? color.opacity(0.15) : Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius:20)
                .stroke(isSelected ? color.opacity(0.5) : Color.white.opacity(0.1),
                        lineWidth:1))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Alert Card

struct AlertCard: View {
    let a: WPAlert
    @State private var expanded = false

    var severityColor: Color {
        switch a.severity {
        case "critical": return .red
        case "high":     return .orange
        case "medium":   return .yellow
        default:         return .blue
        }
    }

    var typeColor: Color {
        switch a.type {
        case "seismic":       return .orange
        case "health":        return .red
        case "weather":       return .blue
        case "acoustic":      return .purple
        case "network":       return .yellow
        case "environmental": return .green
        case "wellness":      return .cyan
        default:              return severityColor
        }
    }

    var typeIcon: String {
        switch a.type {
        case "seismic":       return "waveform.path.ecg"
        case "health":        return "heart.text.square"
        case "weather":       return "cloud.bolt.rain"
        case "acoustic":      return "waveform"
        case "network":       return "antenna.radiowaves.left.and.right"
        case "environmental": return "leaf"
        case "wellness":      return "figure.mind.and.body"
        default:              return "exclamationmark.triangle"
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {

            HStack(spacing:10) {
                ZStack {
                    Circle().fill(severityColor.opacity(0.12))
                        .frame(width:42,height:42)
                    Image(systemName:typeIcon)
                        .foregroundColor(typeColor).font(.subheadline)
                }
                VStack(alignment:.leading,spacing:3) {
                    HStack(spacing:5) {
                        // Type badge
                        Text(a.type.uppercased())
                            .font(.system(size:9,weight:.bold))
                            .foregroundColor(typeColor)
                            .padding(.horizontal,6).padding(.vertical,2)
                            .background(typeColor.opacity(0.12))
                            .clipShape(Capsule())
                        // Severity badge
                        Text(a.severity.uppercased())
                            .font(.system(size:9,weight:.bold))
                            .foregroundColor(severityColor)
                            .padding(.horizontal,6).padding(.vertical,2)
                            .background(severityColor.opacity(0.12))
                            .clipShape(Capsule())
                        Spacer()
                        Text(a.timeAgo)
                            .font(.caption2).foregroundColor(.white.opacity(0.4))
                    }
                    Text(a.title)
                        .font(.subheadline.bold()).foregroundColor(.white)
                        .lineLimit(2)
                }
            }

            // Confidence bar
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:3)
                        .fill(Color.white.opacity(0.08)).frame(height:4)
                    RoundedRectangle(cornerRadius:3).fill(severityColor)
                        .frame(width:g.size.width*a.confidence,height:4)
                }
            }.frame(height:4)

            // Stats row
            HStack(spacing:0) {
                Image(systemName:"iphone")
                    .font(.caption2).foregroundColor(.cyan)
                Text(" \(a.deviceCount.formatted())")
                    .font(.caption).foregroundColor(.cyan)
                    .lineLimit(1).fixedSize()
                Text(" · ").font(.caption).foregroundColor(.white.opacity(0.3))
                Text(a.regions.prefix(2).joined(separator:", "))
                    .font(.caption).foregroundColor(.white.opacity(0.5))
                    .lineLimit(1)
                Spacer()
                Text("\(Int(a.confidence*100))%")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }

            // Expandable detail
            if expanded {
                Text(a.detail)
                    .font(.subheadline).foregroundColor(.white.opacity(0.75))
                    .lineSpacing(3)
                    .transition(.opacity.combined(with:.move(edge:.top)))
            }

            Button(expanded ? "Less ▲" : "Details ▼") {
                withAnimation(.spring(response:0.3)) { expanded.toggle() }
            }
            .font(.caption.bold()).foregroundColor(.cyan)
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:14)
            .stroke(severityColor.opacity(0.2),lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:14))
    }
}

// MARK: - Alert Detail Sheet

struct AlertDetailSheet: View {
    let alert: WPAlert
    @Environment(\.dismiss) var dismiss

    var severityColor: Color {
        switch alert.severity {
        case "critical": return .red
        case "high":     return .orange
        case "medium":   return .yellow
        default:         return .blue
        }
    }

    var typeColor: Color {
        switch alert.type {
        case "seismic":       return .orange
        case "health":        return .red
        case "weather":       return .blue
        case "acoustic":      return .purple
        case "network":       return .yellow
        case "environmental": return .green
        case "wellness":      return .cyan
        default:              return severityColor
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(alignment:.leading,spacing:20) {

                        // Badges
                        HStack(spacing:8) {
                            Text(alert.type.uppercased())
                                .font(.caption.bold()).foregroundColor(typeColor)
                                .padding(.horizontal,12).padding(.vertical,5)
                                .background(typeColor.opacity(0.15)).clipShape(Capsule())
                            Text(alert.severity.uppercased())
                                .font(.caption.bold()).foregroundColor(severityColor)
                                .padding(.horizontal,12).padding(.vertical,5)
                                .background(severityColor.opacity(0.15)).clipShape(Capsule())
                            Spacer()
                            Text(alert.timeAgo)
                                .font(.caption).foregroundColor(.white.opacity(0.4))
                        }

                        Text(alert.title)
                            .font(.title3.bold()).foregroundColor(.white)

                        // Confidence bar
                        VStack(alignment:.leading,spacing:6) {
                            Text("Network confidence")
                                .font(.caption).foregroundColor(.white.opacity(0.5))
                            GeometryReader { g in
                                ZStack(alignment:.leading) {
                                    RoundedRectangle(cornerRadius:4)
                                        .fill(Color.white.opacity(0.1)).frame(height:8)
                                    RoundedRectangle(cornerRadius:4)
                                        .fill(severityColor)
                                        .frame(width:g.size.width*alert.confidence,height:8)
                                }
                            }.frame(height:8)
                            Text("\(Int(alert.confidence*100))% — \(alert.deviceCount.formatted()) devices")
                                .font(.caption).foregroundColor(severityColor)
                        }

                        // Detail text
                        VStack(alignment:.leading,spacing:8) {
                            Text("Signal Detail")
                                .font(.subheadline.bold()).foregroundColor(.white)
                            Text(alert.detail)
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.75))
                                .lineSpacing(4)
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius:12))

                        // Stats
                        VStack(spacing:12) {
                            ADRow(icon:"iphone",
                                  label:"Contributing devices",
                                  value:alert.deviceCount.formatted(),
                                  color:.cyan)
                            ADRow(icon:"mappin.circle",
                                  label:"Regions",
                                  value:alert.regions.joined(separator:", "),
                                  color:.blue)
                            ADRow(icon:"clock",
                                  label:"Detected",
                                  value:alert.timestamp.formatted(
                                    date:.abbreviated,time:.shortened),
                                  color:.white)
                            ADRow(icon:"sensor.tag.radiowaves.forward",
                                  label:"Signal type",
                                  value:alert.type.capitalized,
                                  color:typeColor)
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius:12))

                        // Privacy note
                        HStack(spacing:10) {
                            Image(systemName:"lock.shield.fill")
                                .foregroundColor(.green).font(.subheadline)
                            Text("No personal data used. All signals are anonymized grid-cell aggregates from consenting devices.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.5))
                                .lineSpacing(3)
                        }
                        .padding(12)
                        .background(Color.green.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius:10))
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Alert Detail")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button("Done") { dismiss() }.foregroundColor(.cyan)
                }
            }
        }
    }
}

struct ADRow: View {
    let icon:String; let label:String; let value:String; let color:Color
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:icon).foregroundColor(color)
                .font(.subheadline).frame(width:22)
            VStack(alignment:.leading,spacing:2) {
                Text(label).font(.caption2).foregroundColor(.white.opacity(0.4))
                Text(value).font(.subheadline).foregroundColor(.white)
            }
            Spacer()
        }
    }
}
