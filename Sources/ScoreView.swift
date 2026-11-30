// ScoreView.swift
// WorldPulse — Contribution Score Dashboard View

import SwiftUI
import Combine

struct ScoreView: View {
    @ObservedObject private var scoreManager = ContributionScoreManager.shared
    @State private var selectedTab = 0

    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.15).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        heroCard
                        explanationCard
                        streakCard
                        impactCard
                        Picker("", selection: $selectedTab) {
                            Text("Activity").tag(0)
                            Text("Milestones").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16)
                        if selectedTab == 0 {
                            activityFeed
                        } else {
                            milestonesGrid
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("My Impact")
            .onReceive(Timer.publish(every:30, on:.main, in:.common)
                .autoconnect()) { _ in
                ContributionScoreManager.shared.objectWillChange.send()
            }
            .onReceive(Timer.publish(every:30, on:.main, in:.common)
                .autoconnect()) { _ in
                ContributionScoreManager.shared.objectWillChange.send()
            }
            .navigationBarTitleDisplayMode(.large)
        }
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.2, blue: 0.45),
                             Color(red: 0.02, green: 0.1, blue: 0.28)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                VStack(spacing: 12) {
                    // Level badge
                    HStack(spacing: 8) {
                        Image(systemName: scoreManager.level.icon)
                            .font(.subheadline)
                        Text(scoreManager.level.name.uppercased())
                            .font(.caption.bold())
                            .letterSpacing(0.08)
                    }
                    .foregroundColor(.cyan)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.cyan.opacity(0.15))
                    .clipShape(Capsule())

                    // Total points
                    Text("\(scoreManager.totalPoints.formatted())")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundColor(.white)

                    Text("contribution points")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.6))

                    // Progress to next level
                    if let next = scoreManager.nextLevel {
                        VStack(spacing: 6) {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.white.opacity(0.15))
                                        .frame(height: 8)
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.cyan)
                                        .frame(width: g.size.width * scoreManager.progressToNextLevel, height: 8)
                                }
                            }.frame(height: 8)
                            HStack {
                                Text(scoreManager.level.name)
                                Spacer()
                                Text("\(next.requiredPoints.formatted()) pts to \(next.name)")
                            }
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.5))
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding(28)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))

            // Period stats row
            HStack(spacing: 0) {
                PeriodStat(label: "This Week", value: scoreManager.weeklyPoints.formatted(), color: .cyan)
                Divider().background(Color.white.opacity(0.1)).frame(height: 36)
                PeriodStat(label: "This Month", value: scoreManager.monthlyPoints.formatted(), color: .blue)
                Divider().background(Color.white.opacity(0.1)).frame(height: 36)
                PeriodStat(label: "All Time", value: scoreManager.totalPoints.formatted(), color: .purple)
            }
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Streak Card

    private var explanationCard: some View {
        VStack(alignment:.leading, spacing:10) {
            Text("How contribution works")
                .font(.caption.bold())
                .foregroundColor(.white.opacity(0.5))
                .textCase(.uppercase)
            Text("Every sensor reading your phone contributes helps detect storms, earthquakes, and health signals across the network. Points reflect how much data you've contributed and how many anomalies your device helped identify.")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.75))
                .lineSpacing(4)
            HStack(spacing:16) {
                ScoreExplainPill(icon:"barometer", text:"Readings", color:.cyan)
                ScoreExplainPill(icon:"waveform.path.ecg", text:"Anomalies", color:.orange)
                ScoreExplainPill(icon:"flame.fill", text:"Streaks", color:.yellow)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14)
            .stroke(Color.white.opacity(0.08), lineWidth:1))
    }

    private var streakCard: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Color.orange.opacity(0.15)).frame(width: 52, height: 52)
                Image(systemName: "flame.fill").font(.title2).foregroundColor(.orange)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(scoreManager.streak.streakLabel)
                    .font(.headline).foregroundColor(.white)
                Text("\(scoreManager.streak.streakMultiplier, specifier: "%.1f")x score multiplier active")
                    .font(.caption).foregroundColor(.orange.opacity(0.8))
                Text("Longest: \(scoreManager.streak.longestStreakDays) days  ·  Total active: \(scoreManager.streak.totalActiveDays) days")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }
            Spacer()
            VStack {
                Text("\(scoreManager.streak.currentStreakDays)")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.orange)
                Text("days")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.3), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }

    // MARK: - Impact Card

    private var impactCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your Impact").font(.headline).foregroundColor(.white)
            Text(scoreManager.impactSummary)
                .font(.subheadline).foregroundColor(.white.opacity(0.75))
                .lineSpacing(3)
            HStack(spacing: 12) {
                ImpactStat(icon: "globe.americas.fill", value: "\(scoreManager.confirmedEventCount)", label: "Confirmed events", color: .cyan)
                ImpactStat(icon: "waveform.path.ecg", value: "\(scoreManager.seismicContributions)", label: "Seismic", color: .orange)
                ImpactStat(icon: "hurricane", value: "\(scoreManager.stormContributions)", label: "Storms", color: .blue)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }

    // MARK: - Activity Feed

    private var activityFeed: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent Activity")
                .font(.headline).foregroundColor(.white)
                .padding(.horizontal, 16)

            if scoreManager.recentEvents.isEmpty {
                Text("No activity yet. Sensors are initializing.")
                    .font(.subheadline).foregroundColor(.white.opacity(0.4))
                    .frame(maxWidth: .infinity).padding(30)
            } else {
                ForEach(scoreManager.recentEvents.prefix(20)) { event in
                    ScoreEventRow(event: event)
                }
            }
        }
    }

    // MARK: - Milestones Grid

    private var milestonesGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !scoreManager.achievedMilestones.isEmpty {
                Text("Achieved")
                    .font(.headline).foregroundColor(.white)
                    .padding(.horizontal, 16)
                ForEach(scoreManager.achievedMilestones) { m in
                    MilestoneRow(milestone: m, achieved: true)
                }
            }
            Text("Upcoming")
                .font(.headline).foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.top, 8)
            ForEach(scoreManager.pendingMilestones) { m in
                MilestoneRow(milestone: m, achieved: false)
            }
        }
    }
}

// MARK: - Supporting Views

struct PeriodStat: View {
    let label: String; let value: String; let color: Color
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.4))
        }.frame(maxWidth: .infinity).padding(.vertical, 12)
    }
}

struct ImpactStat: View {
    let icon: String; let value: String; let label: String; let color: Color
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3).foregroundColor(color)
            Text(value).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundColor(.white)
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.5)).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct ScoreEventRow: View {
    let event: ScoreEvent
    var color: Color { event.eventType.isHighValue ? .cyan : .white.opacity(0.4) }
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(color.opacity(0.12)).frame(width: 38, height: 38)
                Image(systemName: event.eventType.icon).foregroundColor(color).font(.subheadline)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.context.isEmpty ? event.eventType.displayName : event.context)
                    .font(.subheadline).foregroundColor(.white)
                Text(event.timeAgo).font(.caption).foregroundColor(.white.opacity(0.4))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("+\(event.totalPoints)")
                    .font(.subheadline.bold()).foregroundColor(color)
                if event.multiplier > 1.0 {
                    Text("\(event.multiplier, specifier: "%.1f")x")
                        .font(.caption2).foregroundColor(.orange.opacity(0.7))
                }
            }
        }
        .padding(12)
        .background(event.eventType.isHighValue ? Color.cyan.opacity(0.05) : Color.white.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
    }
}

struct MilestoneRow: View {
    let milestone: Milestone; let achieved: Bool
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(achieved ? Color.cyan.opacity(0.15) : Color.white.opacity(0.05))
                    .frame(width: 44, height: 44)
                Image(systemName: milestone.icon)
                    .foregroundColor(achieved ? .cyan : .white.opacity(0.2))
                    .font(.headline)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(milestone.title)
                    .font(.subheadline.bold())
                    .foregroundColor(achieved ? .white : .white.opacity(0.4))
                Text(milestone.description)
                    .font(.caption).foregroundColor(.white.opacity(0.4)).lineLimit(2)
                if achieved, let date = milestone.achievedAt {
                    Text("Achieved \(date, style: .date)")
                        .font(.caption2).foregroundColor(.cyan.opacity(0.7))
                }
            }
            Spacer()
            if achieved {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.cyan)
            }
        }
        .padding(14)
        .background(achieved ? Color.cyan.opacity(0.04) : Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(achieved ? Color.cyan.opacity(0.3) : Color.white.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }
}

extension Text {
    func letterSpacing(_ val: CGFloat) -> Text { self }
}
struct ScoreExplainPill: View {
    let icon: String; let text: String; let color: Color
    var body: some View {
        HStack(spacing:4) {
            Image(systemName:icon).font(.caption).foregroundColor(color)
            Text(text).font(.caption2).foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal,10).padding(.vertical,6)
        .background(color.opacity(0.1))
        .clipShape(Capsule())
    }
}
