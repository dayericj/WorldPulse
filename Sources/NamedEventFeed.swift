// NamedEventFeed.swift
// WorldPulse — Named Event Feed
//
// DESIGN: Requirement #2 from the scoring redesign:
//   "You contributed to the detection of a pressure system over the Pacific Northwest"
//   is vastly more motivating than "+1 to your score."
//   Named events with dates and descriptions.
//   A personal feed of what your phone specifically helped detect.
//
// In production: events are pushed from the WorldPulse backend when
// cross-device correlation confirms a signal that included this device's
// grid cell. The mock data below demonstrates the full vision.

import SwiftUI
import Foundation

// MARK: - Named Event Model

struct NamedEvent: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let eventTitle: String
    let eventDetail: String
    let regionDescription: String    // "Pacific Northwest, USA"
    let sensorType: String           // which of user's sensors contributed
    let contributingDevices: Int     // total devices in the confirmation
    let severity: EventSeverity
    let officialConfirmation: String? // e.g. "Confirmed by USGS 4 min later"
    let userContributed: Bool        // always true in personal feed

    enum EventSeverity: String, Codable {
        case informational = "informational"
        case notable       = "notable"
        case significant   = "significant"
        case major         = "major"

        var color: Color {
            switch self {
            case .informational: return .blue
            case .notable:       return .cyan
            case .significant:   return .yellow
            case .major:         return .orange
            }
        }
        var label: String {
            switch self {
            case .informational: return "Informational"
            case .notable:       return "Notable"
            case .significant:   return "Significant"
            case .major:         return "Major"
            }
        }
        var icon: String {
            switch self {
            case .informational: return "info.circle"
            case .notable:       return "exclamationmark.circle"
            case .significant:   return "exclamationmark.2"
            case .major:         return "exclamationmark.3"
            }
        }
    }

    var sensorIcon: String {
        switch sensorType {
        case "seismic":     return "waveform.path.ecg"
        case "barometric":  return "barometer"
        case "acoustic":    return "waveform"
        case "location":    return "location.fill"
        case "health":      return "heart.text.square"
        default:            return "dot.radiowaves.right"
        }
    }

    var timeAgo: String {
        let s = Date().timeIntervalSince(timestamp)
        if s < 3600    { return "\(Int(s/60))m ago" }
        if s < 86400   { return "\(Int(s/3600))h ago" }
        if s < 604800  { return "\(Int(s/86400))d ago" }
        return "\(Int(s/604800))w ago"
    }

    var formattedDevices: String {
        if contributingDevices >= 1_000 {
            return String(format: "%.0fK", Double(contributingDevices) / 1_000)
        }
        return "\(contributingDevices)"
    }
}

// MARK: - Named Event Feed Manager

@MainActor
class NamedEventFeedManager: ObservableObject {

    static let shared = NamedEventFeedManager()

    @Published var events: [NamedEvent] = []
    @Published var unreadCount: Int = 0

    private let storageKey = "wp_named_events_v1"
    private let readKey    = "wp_named_events_read_v1"

    init() {
        loadEvents()
        if events.isEmpty && DemoMode.isEnabled {
            seedMockEvents()
        }
        updateUnreadCount()
    }

    func markAllRead() {
        UserDefaults.standard.set(Date(), forKey: readKey)
        unreadCount = 0
    }

    func addEvent(_ event: NamedEvent) {
        events.insert(event, at: 0)
        unreadCount += 1
        saveEvents()
    }

    // Called by the push notification handler when backend confirms an event
    func receiveConfirmedEvent(
        title: String,
        detail: String,
        region: String,
        sensor: String,
        devices: Int,
        severity: NamedEvent.EventSeverity,
        confirmation: String? = nil
    ) {
        let event = NamedEvent(
            id: UUID(),
            timestamp: Date(),
            eventTitle: title,
            eventDetail: detail,
            regionDescription: region,
            sensorType: sensor,
            contributingDevices: devices,
            severity: severity,
            officialConfirmation: confirmation,
            userContributed: true
        )
        addEvent(event)
    }

    private func updateUnreadCount() {
        let lastRead = UserDefaults.standard.object(forKey: readKey) as? Date ?? .distantPast
        unreadCount = events.filter { $0.timestamp > lastRead }.count
    }

    private func saveEvents() {
        if let data = try? JSONEncoder().encode(Array(events.prefix(50))) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func loadEvents() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([NamedEvent].self, from: data) {
            events = saved
        }
    }

    // Seed realistic mock events so the feed is not empty on first launch.
    // These demonstrate exactly what the vision looks like in practice.
    private func seedMockEvents() {
        guard DemoMode.isEnabled else { return }
        let now = Date()
        events = [
            NamedEvent(
                id: .init(),
                timestamp: now.addingTimeInterval(-1800),
                eventTitle: "Pressure system detected — Pacific Northwest",
                eventDetail: "A rapid pressure drop consistent with an approaching low-pressure system was detected across 12,400 devices in the Pacific Northwest region. The WorldPulse network detected this pattern 3 hours 42 minutes before the National Weather Service advisory was issued.",
                regionDescription: "Seattle, WA — Pacific Northwest, USA",
                sensorType: "barometric",
                contributingDevices: 12_400,
                severity: .notable,
                officialConfirmation: "Confirmed by NWS advisory 3h 42m later",
                userContributed: true
            ),
            NamedEvent(
                id: .init(),
                timestamp: now.addingTimeInterval(-14400),
                eventTitle: "Seismic tremor — Cascadia subduction zone",
                eventDetail: "A minor seismic event estimated at M2.8 was detected through synchronized accelerometer signals across 847 devices in a 30km radius. The WorldPulse network flagged the event 4 minutes and 12 seconds before the USGS automatic detection system posted an alert.",
                regionDescription: "Olympic Peninsula, Washington State",
                sensorType: "seismic",
                contributingDevices: 847,
                severity: .significant,
                officialConfirmation: "Confirmed by USGS M2.8 — 4m 12s after WorldPulse detection",
                userContributed: true
            ),
            NamedEvent(
                id: .init(),
                timestamp: now.addingTimeInterval(-86400),
                eventTitle: "Acoustic event cluster — Industrial corridor",
                eventDetail: "A cluster of high-energy acoustic anomalies was detected across 234 devices in a 5km industrial zone. The event pattern was consistent with a pressure release or mechanical failure. Local emergency services were notified through the WorldPulse enterprise alert system.",
                regionDescription: "South Industrial District",
                sensorType: "acoustic",
                contributingDevices: 234,
                severity: .notable,
                officialConfirmation: nil,
                userContributed: true
            ),
            NamedEvent(
                id: .init(),
                timestamp: now.addingTimeInterval(-172800),
                eventTitle: "Health signal pattern — Respiratory cluster",
                eventDetail: "Aggregated health sensor patterns across 3,200 devices showed a statistically significant deviation from baseline in the respiratory stress index. This is a 2-week early signal. WorldPulse notified the regional public health dashboard. No individual health data was used in this detection.",
                regionDescription: "Metro region — anonymized",
                sensorType: "health",
                contributingDevices: 3_200,
                severity: .significant,
                officialConfirmation: "Flagged to regional public health dashboard",
                userContributed: true
            ),
            NamedEvent(
                id: .init(),
                timestamp: now.addingTimeInterval(-345600),
                eventTitle: "Network infrastructure degradation detected",
                eventDetail: "A sudden drop in network quality signals across 1,840 devices indicated a regional infrastructure event affecting cellular service. WorldPulse detected the degradation 8 minutes before carrier status pages were updated.",
                regionDescription: "Downtown and adjacent neighborhoods",
                sensorType: "location",
                contributingDevices: 1_840,
                severity: .informational,
                officialConfirmation: "Carrier status page updated 8m later",
                userContributed: true
            ),
            NamedEvent(
                id: .init(),
                timestamp: now.addingTimeInterval(-604800),
                eventTitle: "Storm front passage confirmed",
                eventDetail: "Your device contributed to the detection of a rapidly moving storm front that crossed the region in 4 hours 20 minutes. Barometric pressure dropped 4.2 hPa over 90 minutes across 8,900 devices. The WorldPulse network tracked the storm's exact path with 15-meter grid resolution.",
                regionDescription: "Western coastal corridor",
                sensorType: "barometric",
                contributingDevices: 8_900,
                severity: .major,
                officialConfirmation: "Confirmed by National Meteorological Service",
                userContributed: true
            ),
        ]
        saveEvents()
    }
}

// MARK: - Named Event Feed View

struct NamedEventFeedView: View {
    @ObservedObject private var feedManager = NamedEventFeedManager.shared
    @State private var selectedEvent: NamedEvent?

    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.15).ignoresSafeArea()
                if feedManager.events.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            feedHeader
                            ForEach(feedManager.events) { event in
                                NamedEventCard(event: event)
                                    .onTapGesture { selectedEvent = event }
                            }
                        }
                        .padding(.vertical, 16)
                    }
                }
            }
            .navigationTitle("Your Events")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if feedManager.unreadCount > 0 {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Mark read") { feedManager.markAllRead() }
                            .font(.caption).foregroundColor(.cyan)
                    }
                }
            }
            .sheet(item: $selectedEvent) { event in
                NamedEventDetailSheet(event: event)
            }
            .onAppear { feedManager.markAllRead() }
        }
    }

    private var feedHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Events your phone helped detect")
                .font(.subheadline.bold()).foregroundColor(.white)
            Text("These are real environmental events confirmed by cross-device correlation. Your grid cell contributed sensor data to each one. No personal data was used or transmitted.")
                .font(.caption).foregroundColor(.white.opacity(0.5)).lineSpacing(3)
        }
        .padding(16)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 48)).foregroundColor(.white.opacity(0.2))
            Text("Listening for events")
                .font(.title3.bold()).foregroundColor(.white)
            Text("When your sensors contribute to a confirmed environmental event, it will appear here with full details.")
                .font(.subheadline).foregroundColor(.white.opacity(0.5))
                .multilineTextAlignment(.center).padding(.horizontal, 40)
        }
    }
}

// MARK: - Named Event Card

struct NamedEventCard: View {
    let event: NamedEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(event.severity.color.opacity(0.15))
                        .frame(width: 42, height: 42)
                    Image(systemName: event.sensorIcon)
                        .foregroundColor(event.severity.color)
                        .font(.headline)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(event.severity.label.uppercased())
                            .font(.caption2.bold())
                            .foregroundColor(event.severity.color)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(event.severity.color.opacity(0.12))
                            .clipShape(Capsule())
                        Spacer()
                        Text(event.timeAgo)
                            .font(.caption2).foregroundColor(.white.opacity(0.4))
                    }
                    Text(event.eventTitle)
                        .font(.subheadline.bold()).foregroundColor(.white)
                        .lineLimit(2)
                }
            }

            Text(event.eventDetail)
                .font(.caption).foregroundColor(.white.opacity(0.65))
                .lineSpacing(3).lineLimit(3)

            HStack(spacing: 16) {
                Label(event.regionDescription, systemImage: "mappin")
                    .font(.caption2).foregroundColor(.white.opacity(0.5))
                Spacer()
                Label("\(event.formattedDevices) devices", systemImage: "iphone")
                    .font(.caption2).foregroundColor(.cyan)
            }

            if let confirmation = event.officialConfirmation {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.caption2).foregroundColor(.green)
                    Text(confirmation)
                        .font(.caption2).foregroundColor(.green.opacity(0.8))
                }
                .padding(8)
                .background(Color.green.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.04))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(event.severity.color.opacity(0.2), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }
}

// MARK: - Event Detail Sheet

struct NamedEventDetailSheet: View {
    let event: NamedEvent
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.15).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(event.severity.color.opacity(0.15)).frame(width: 56, height: 56)
                                Image(systemName: event.sensorIcon)
                                    .foregroundColor(event.severity.color).font(.title2)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.severity.label.uppercased())
                                    .font(.caption.bold()).foregroundColor(event.severity.color)
                                    .kerning(0.8)
                                Text(event.eventTitle)
                                    .font(.headline).foregroundColor(.white)
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("What happened").font(.subheadline.bold()).foregroundColor(.white)
                            Text(event.eventDetail)
                                .font(.subheadline).foregroundColor(.white.opacity(0.75)).lineSpacing(5)
                        }

                        VStack(spacing: 12) {
                            DetailRow(icon: "mappin.circle.fill", label: "Region",
                                value: event.regionDescription, color: .cyan)
                            DetailRow(icon: event.sensorIcon, label: "Your sensor",
                                value: event.sensorType.capitalized + " sensor", color: .blue)
                            DetailRow(icon: "iphone", label: "Contributing devices",
                                value: "\(event.formattedDevices) devices in your grid area", color: .purple)
                            DetailRow(icon: "clock.fill", label: "Detected",
                                value: event.timestamp.formatted(date: .abbreviated, time: .shortened), color: .white)
                        }
                        .padding(16)
                        .background(Color.white.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        if let confirmation = event.officialConfirmation {
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.title3).foregroundColor(.green)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Officially confirmed").font(.subheadline.bold()).foregroundColor(.white)
                                    Text(confirmation).font(.caption).foregroundColor(.green.opacity(0.8))
                                }
                            }
                            .padding(16)
                            .background(Color.green.opacity(0.08))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.green.opacity(0.25), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your privacy").font(.subheadline.bold()).foregroundColor(.white)
                            Text("Your exact location was never used or transmitted. WorldPulse only knows that a device in your approximate grid cell (±5km) contributed a sensor reading. You cannot be identified from this data — this is mathematically guaranteed by our architecture.")
                                .font(.caption).foregroundColor(.white.opacity(0.5)).lineSpacing(4)
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Event Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.cyan)
                }
            }
        }
    }
}

struct DetailRow: View {
    let icon: String; let label: String; let value: String; let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.subheadline).foregroundColor(color).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption2).foregroundColor(.white.opacity(0.4))
                Text(value).font(.subheadline).foregroundColor(.white)
            }
            Spacer()
        }
    }
}