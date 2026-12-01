// DemoMode.swift
// WorldPulse — Central switch for simulated/demo content
//
// WHY THIS EXISTS:
//   The app previously displayed fabricated network data (invented alerts,
//   mock event feeds with agency confirmations, synthetic city rankings,
//   "1.5B devices" hero stats) as if it were live. For a company applying
//   for federal research funding, unlabeled simulated data is an integrity
//   risk (and an App Review 2.3.1 risk). All simulated content is now:
//     1. Compiled in ONLY when demo mode is enabled, and
//     2. Visibly labeled with SimulatedDataBanner / DemoBadge wherever shown.
//
// HOW TO USE:
//   - Debug builds: demo content ON by default (for development/screens).
//   - Release/TestFlight builds: demo content OFF. The app shows honest
//     pilot-scale data only.
//   - To produce a labeled investor-demo release build, add
//     WORLDPULSE_DEMO to Active Compilation Conditions
//     (Build Settings → Swift Compiler – Custom Flags) for that scheme.
//     The banner still shows — demo builds are labeled, always.

import SwiftUI

enum DemoMode {
    /// True when simulated/demo content may be generated and shown.
    /// Simulated content must ALWAYS be visibly labeled — this flag
    /// controls availability, never disclosure.
    static var isEnabled: Bool {
        // Debug builds no longer enable demo content: the banner/badge were
        // never wired into the views, so demo alerts appeared unlabeled.
        #if WORLDPULSE_DEMO
        return true
        #else
        return false
        #endif
    }
}

/// Real, current facts about the network. Update these as the pilot grows —
/// they are the ONLY numbers the hero card is allowed to display in
/// non-demo builds.
enum PilotConfig {
    static let deviceCount = 10
    static let regionLabel = "Palo Alto, CA"
    /// Shown in the app. No device count: only phones running the current
    /// build count, and that number changes — keep it out of the UI.
    static let statusLine = "Research pilot · \(regionLabel)"
    /// Validation claim, correctly scoped. Keep the qualifiers.
    static let validationLine = "r = 0.97 vs. co-located NOAA ASOS (barometric pressure, stationary outdoor)"
}

/// Full-width banner. Place at the top of any screen that contains
/// simulated content. Deliberately loud — it must survive screenshots.
struct SimulatedDataBanner: View {
    var text: String = "SIMULATED DATA — illustrative preview, not real network activity"
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
            Text(text)
                .font(.caption.bold())
                .multilineTextAlignment(.leading)
        }
        .foregroundColor(.black)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color.yellow.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Warning: simulated data. This is an illustrative preview, not real network activity.")
    }
}

/// Small inline capsule for tagging individual simulated rows/cards.
struct DemoBadge: View {
    var body: some View {
        Text("DEMO")
            .font(.system(size: 9, weight: .heavy))
            .foregroundColor(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.yellow.opacity(0.9))
            .clipShape(Capsule())
            .accessibilityLabel("Demo content")
    }
}
