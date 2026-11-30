// MainTabView.swift
// WorldPulse — Main Navigation

import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var cm: ConsentManager
    @EnvironmentObject var so: SensorOrchestrator
    @EnvironmentObject var ae: AlertEngine
    @StateObject private var feed = NamedEventFeedManager.shared

    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage:"globe.americas.fill") }

            EnvironmentalView()
                .tabItem { Label("Environment", systemImage:"barometer") }

            AlertsView()
                .tabItem { Label("Alerts", systemImage:"exclamationmark.triangle.fill") }
                .badge(ae.alerts.filter { $0.severity=="high" || $0.severity=="critical" }.count)

            CommunityScoreView()
                .tabItem { Label("Community", systemImage:"person.3.fill") }

            NamedEventFeedView()
                .tabItem { Label("Events", systemImage:"antenna.radiowaves.left.and.right") }
                .badge(feed.unreadCount)

            SensorsView()
                .tabItem { Label("Sensors", systemImage:"waveform.path.ecg") }

            ScoreView()
                .tabItem { Label("Score", systemImage:"star.circle.fill") }

            PrivacyView()
                .tabItem { Label("Privacy", systemImage:"lock.shield.fill") }
        }
        .tint(.cyan)
        .onAppear { so.startAll(consents: cm.consents) }
    }
}