import SwiftUI
import UIKit

struct HealthView: View {
    @ObservedObject private var sensor = HealthKitSensor.shared
    @EnvironmentObject var so: SensorOrchestrator

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05,green:0.07,blue:0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing:16) {
                        authBanner
                        if sensor.isAuthorized {
                            deviationCard
                            metricsGrid
                            privacyCard
                        }
                    }.padding(16)
                }
            }
            .navigationTitle("Health Signals")
            .onAppear {
                Task {
                    if !sensor.isAuthorized {
                        let granted = await sensor.requestAuthorization()
                        if granted, let cell = so.currentCell {
                            sensor.startSampling(gridCell: cell)
                        }
                    } else if let cell = so.currentCell {
                        sensor.startSampling(gridCell: cell)
                    }
                }
            }
        }
    }

    // MARK: - Auth Banner

    private var authBanner: some View {
        VStack(spacing:12) {
            HStack(spacing:14) {
                ZStack {
                    Circle()
                        .fill(sensor.isAuthorized ?
                            Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                        .frame(width:48, height:48)
                    Image(systemName: sensor.isAuthorized ?
                        "heart.text.square.fill" : "heart.slash")
                        .foregroundColor(sensor.isAuthorized ? .green : .orange)
                        .font(.title3)
                }
                VStack(alignment:.leading, spacing:4) {
                    Text(sensor.isAuthorized ?
                        "Health monitoring active" :
                        "Health monitoring needs access")
                        .font(.headline).foregroundColor(.white)
                    Text(sensor.authorizationStatus)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                        .fixedSize(horizontal:false, vertical:true)
                }
                Spacer()
            }

            if !sensor.isAuthorized {
                // Full width enable button — easier to tap
                Button {
                    Task { @MainActor in
                        let granted = await sensor.requestAuthorization()
                        if granted {
                            let cell = SensorOrchestrator.shared.currentCell ?? GridCell(
                                .init(latitude:37.33, longitude:-122.03))
                            sensor.startSampling(gridCell: cell)
                        }
                    }
                } label: {
                    HStack(spacing:8) {
                        Image(systemName:"heart.text.square.fill")
                        Text("Connect Apple Health")
                            .font(.subheadline.bold())
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth:.infinity)
                    .padding(.vertical,12)
                    .background(Color.orange)
                    .clipShape(RoundedRectangle(cornerRadius:12))
                }

                // Settings deep link if previously denied
                Button {
                    if let url = URL(string:UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Or open Settings → Privacy → Health")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.4))
                }
            }
        }
        .padding(16)
        .background(sensor.isAuthorized ?
            Color.green.opacity(0.06) : Color.orange.opacity(0.06))
        .overlay(RoundedRectangle(cornerRadius:14)
            .stroke(sensor.isAuthorized ?
                Color.green.opacity(0.3) : Color.orange.opacity(0.3),
                lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:14))
    }

    // MARK: - Deviation Score Card

    private var deviationCard: some View {
        VStack(spacing:16) {
            // Explanation
            VStack(alignment:.leading, spacing:8) {
                Text("WHAT DOES THIS MEAN?")
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.5))
                Text("This score measures how much your health signals differ from your personal 30-day baseline. A low deviation means your health patterns are normal. A high deviation may indicate stress, illness, or recovery — and contributes to population-level outbreak detection across the network.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
                    .lineSpacing(4)
                HStack(spacing:12) {
                    HealthExplainPill(text:"< 15%", label:"Normal", color:.green)
                    HealthExplainPill(text:"15-40%", label:"Notable", color:.orange)
                    HealthExplainPill(text:"> 40%", label:"Significant", color:.red)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius:12))

            HStack {
                VStack(alignment:.leading, spacing:4) {
                    Text("Your baseline deviation")
                        .font(.headline).foregroundColor(.white)
                    Text("Anonymized aggregate — no individual data transmitted")
                        .font(.caption).foregroundColor(.white.opacity(0.5))
                }
                Spacer()
                if let date = sensor.lastSignalDate {
                    VStack(alignment:.trailing, spacing:2) {
                        Text("Last sampled")
                            .font(.caption2).foregroundColor(.white.opacity(0.35))
                        Text(date, style:.relative)
                            .font(.caption2).foregroundColor(.white.opacity(0.5))
                    }
                }
            }

            // Big deviation score
            HStack(alignment:.lastTextBaseline, spacing:6) {
                Text(String(format:"%.0f", sensor.lastDeviationScore * 100))
                    .font(.system(size:56, weight:.bold, design:.rounded))
                    .foregroundColor(deviationColor)
                Text("%")
                    .font(.title2).foregroundColor(deviationColor.opacity(0.7))
                Spacer()
                VStack(alignment:.trailing, spacing:4) {
                    Text(deviationLabel)
                        .font(.subheadline.bold()).foregroundColor(deviationColor)
                    Text(sensor.lastDeviationScore < 0.15 ?
                        "Within normal range" :
                        "Signal transmitted to network")
                        .font(.caption).foregroundColor(.white.opacity(0.5))
                }
            }

            // Progress bar
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:4)
                        .fill(Color.white.opacity(0.08)).frame(height:8)
                    RoundedRectangle(cornerRadius:4)
                        .fill(deviationColor)
                        .frame(width:g.size.width * min(1, sensor.lastDeviationScore * 2.5),
                               height:8)
                    // Threshold marker at 15%
                    Rectangle()
                        .fill(Color.white.opacity(0.4))
                        .frame(width:2, height:14)
                        .offset(x: g.size.width * 0.375)
                }
            }.frame(height:8)

            HStack {
                Text(String(format:"%.0f%%", HealthKitSensor.shared.lastDeviationScore * 100)).font(.caption2).foregroundColor(.white.opacity(0.7))
                Spacer()
                Text("Threshold 15%").font(.caption2).foregroundColor(.white.opacity(0.3))
                Spacer()
                Text("40%+").font(.caption2).foregroundColor(.white.opacity(0.3))
            }
        }
        .padding(18)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:16)
            .stroke(deviationColor.opacity(0.3), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:16))
    }

    // MARK: - Metrics Grid

    private var metricsGrid: some View {
        VStack(alignment:.leading, spacing:12) {
            Text("Individual signals")
                .font(.headline).foregroundColor(.white)
            // Signal explanation
            VStack(alignment:.leading, spacing:6) {
                Text("Each signal compares your recent 7-day average against your 30-day baseline. Heart rate and HRV come from Apple Watch. Steps come from iPhone motion. Respiratory rate requires Apple Watch sleep tracking.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                    .lineSpacing(4)
            }
            .padding(12)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius:12))

            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())],
                      spacing:12) {
                ForEach(sensor.metrics) { metric in
                    MetricCard(metric: metric)
                }
            }
        }
    }

    // MARK: - Privacy Card

    private var privacyCard: some View {
        VStack(alignment:.leading, spacing:12) {
            Label("What is transmitted", systemImage:"lock.shield.fill")
                .font(.subheadline.bold()).foregroundColor(.white)
            VStack(spacing:8) {
                PrivacyRow(
                    icon:"checkmark.circle.fill", color:.green,
                    text:"Deviation score only (e.g. 0.23)")
                PrivacyRow(
                    icon:"checkmark.circle.fill", color:.green,
                    text:"Grid cell — never your exact location")
                PrivacyRow(
                    icon:"checkmark.circle.fill", color:.green,
                    text:"Only transmitted when above 15% threshold")
                PrivacyRow(
                    icon:"xmark.circle.fill", color:.red,
                    text:"Your actual heart rate — never transmitted")
                PrivacyRow(
                    icon:"xmark.circle.fill", color:.red,
                    text:"Your step count — never transmitted")
                PrivacyRow(
                    icon:"xmark.circle.fill", color:.red,
                    text:"Any personally identifiable information")
            }
        }
        .padding(16)
        .background(Color.green.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius:14)
            .stroke(Color.green.opacity(0.2), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:14))
    }

    // MARK: - Helpers

    private var deviationColor: Color {
        switch sensor.lastDeviationScore {
        case 0..<0.05:    return .green
        case 0.05..<0.15: return .yellow
        case 0.15..<0.30: return .orange
        default:           return .red
        }
    }

    private var deviationLabel: String {
        switch sensor.lastDeviationScore {
        case 0..<0.05:    return "Normal"
        case 0.05..<0.15: return "Slight shift"
        case 0.15..<0.30: return "Notable shift"
        default:           return "Significant shift"
        }
    }
}

// MARK: - Supporting Views

struct MetricCard: View {
    let metric: HealthMetric
    var statusColor: Color {
        switch metric.statusColor {
        case "green":  return .green
        case "yellow": return .yellow
        case "orange": return .orange
        case "red":    return .red
        default:       return .gray
        }
    }
    var iconColor: Color {
        switch metric.color {
        case "red":   return .red
        case "green": return .green
        case "blue":  return .blue
        default:      return .cyan
        }
    }
    var body: some View {
        VStack(alignment:.leading, spacing:10) {
            HStack {
                Image(systemName:metric.icon)
                    .foregroundColor(iconColor).font(.subheadline)
                Spacer()
                Text(metric.statusLabel)
                    .font(.caption2.bold()).foregroundColor(statusColor)
            }
            Text(metric.name)
                .font(.caption.bold()).foregroundColor(.white)
            HStack(alignment:.lastTextBaseline, spacing:3) {
                Text("\(metric.deviationPercent)%")
                    .font(.system(size:22, weight:.bold, design:.rounded))
                    .foregroundColor(statusColor)
                Text("deviation")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:3)
                        .fill(Color.white.opacity(0.08)).frame(height:5)
                    RoundedRectangle(cornerRadius:3)
                        .fill(statusColor)
                        .frame(width:g.size.width * min(1, Double(metric.deviationPercent)/40.0),
                               height:5)
                }
            }.frame(height:5)
        }
        .padding(14)
        .background(Color.white.opacity(0.04))
        .overlay(RoundedRectangle(cornerRadius:12)
            .stroke(statusColor.opacity(0.25), lineWidth:1))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}

struct PrivacyRow: View {
    let icon:String; let color:Color; let text:String
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:icon).foregroundColor(color).font(.caption)
            Text(text).font(.caption).foregroundColor(.white.opacity(0.7))
            Spacer()
        }
    }
}
struct HealthExplainPill: View {
    let text: String; let label: String; let color: Color
    var body: some View {
        VStack(spacing:2) {
            Text(text).font(.caption.bold()).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.6))
        }
        .padding(.horizontal,12).padding(.vertical,6)
        .background(color.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius:8))
        .overlay(RoundedRectangle(cornerRadius:8)
            .stroke(color.opacity(0.3), lineWidth:0.5))
        .frame(maxWidth:.infinity)
    }
}
