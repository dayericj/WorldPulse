// ContributionScore.swift
// WorldPulse — Redesigned Contribution Scoring System
//
// DESIGN PRINCIPLES:
//   1. Reward signal QUALITY and RARITY, not just quantity of readings
//   2. Event-driven milestones, not just a running total
//   3. Honest, specific impact language — no fabricated "lives saved" math
//   4. Streak mechanics for retention without punishing inactivity
//   5. City/community scores alongside individual scores
//   6. Privacy-safe: no leaderboard of individuals, only aggregate community stats

import Foundation
import UIKit
import Combine

// MARK: - Score Event Types

enum ScoreEventType: String, Codable, CaseIterable {
    // Routine readings — low value, high frequency
    case locationReading       = "location_reading"
    case barometricReading     = "barometric_reading"
    case motionReading         = "motion_reading"
    case networkReading        = "network_reading"

    // Anomaly detections — medium value, low frequency
    case barometricAnomaly     = "barometric_anomaly"
    case seismicAnomaly        = "seismic_anomaly"
    case acousticAnomaly       = "acoustic_anomaly"
    case weatherFrontDetected  = "weather_front"

    // Confirmed events — high value, rare
    case seismicEventConfirmed = "seismic_confirmed"
    case stormSystemConfirmed  = "storm_confirmed"
    case outbreakSignalConfirmed = "outbreak_confirmed"
    case networkOutageConfirmed = "network_outage_confirmed"

    // Participation milestones
    case dailyParticipation    = "daily_participation"
    case weeklyStreak          = "weekly_streak"
    case monthlyMilestone      = "monthly_milestone"

    var basePoints: Int {
        switch self {
        // Routine — 1 point each
        case .locationReading, .barometricReading,
             .motionReading, .networkReading:
            return 1

        // Anomaly detected on-device — 10-25 points
        case .barometricAnomaly:     return 15
        case .seismicAnomaly:        return 25
        case .acousticAnomaly:       return 20
        case .weatherFrontDetected:  return 10

        // Confirmed by cross-device correlation — 50-200 points
        case .seismicEventConfirmed:     return 100
        case .stormSystemConfirmed:      return 75
        case .outbreakSignalConfirmed:   return 200
        case .networkOutageConfirmed:    return 50

        // Participation
        case .dailyParticipation:   return 5
        case .weeklyStreak:         return 50
        case .monthlyMilestone:     return 200
        }
    }

    var displayName: String {
        switch self {
        case .locationReading:           return "Location signal"
        case .barometricReading:         return "Pressure reading"
        case .motionReading:             return "Motion reading"
        case .networkReading:            return "Network reading"
        case .barometricAnomaly:         return "Pressure anomaly detected"
        case .seismicAnomaly:            return "Ground motion detected"
        case .acousticAnomaly:           return "Acoustic event detected"
        case .weatherFrontDetected:      return "Weather front detected"
        case .seismicEventConfirmed:     return "Contributed to earthquake detection"
        case .stormSystemConfirmed:      return "Contributed to storm system detection"
        case .outbreakSignalConfirmed:   return "Contributed to health signal detection"
        case .networkOutageConfirmed:    return "Contributed to outage detection"
        case .dailyParticipation:        return "Daily participation"
        case .weeklyStreak:              return "Weekly streak bonus"
        case .monthlyMilestone:          return "Monthly milestone"
        }
    }

    var icon: String {
        switch self {
        case .locationReading:           return "location.fill"
        case .barometricReading:         return "barometer"
        case .motionReading:             return "waveform.path"
        case .networkReading:            return "antenna.radiowaves.left.and.right"
        case .barometricAnomaly:         return "cloud.bolt"
        case .seismicAnomaly:            return "waveform.path.ecg"
        case .acousticAnomaly:           return "waveform"
        case .weatherFrontDetected:      return "cloud.bolt.rain"
        case .seismicEventConfirmed:     return "waveform.path.ecg.rectangle"
        case .stormSystemConfirmed:      return "hurricane"
        case .outbreakSignalConfirmed:   return "heart.text.square"
        case .networkOutageConfirmed:    return "antenna.radiowaves.left.and.right.slash"
        case .dailyParticipation:        return "checkmark.circle"
        case .weeklyStreak:              return "flame.fill"
        case .monthlyMilestone:          return "star.fill"
        }
    }

    var isHighValue: Bool {
        switch self {
        case .seismicEventConfirmed, .stormSystemConfirmed,
             .outbreakSignalConfirmed, .networkOutageConfirmed,
             .weeklyStreak, .monthlyMilestone:
            return true
        default:
            return false
        }
    }
}

// MARK: - Score Event Record

struct ScoreEvent: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let eventType: ScoreEventType
    let points: Int
    let multiplier: Double        // streak or quality multiplier applied
    let totalPoints: Int          // points * multiplier, rounded
    let context: String           // human-readable context string
    let gridCell: GridCell?       // where it happened (grid cell, never exact)

    init(
        eventType: ScoreEventType,
        multiplier: Double = 1.0,
        context: String = "",
        gridCell: GridCell? = nil
    ) {
        self.id = UUID()
        self.timestamp = Date()
        self.eventType = eventType
        self.points = eventType.basePoints
        self.multiplier = multiplier
        self.totalPoints = Int((Double(eventType.basePoints) * multiplier).rounded())
        self.context = context
        self.gridCell = gridCell
    }

    var timeAgo: String {
        let s = Date().timeIntervalSince(timestamp)
        if s < 60   { return "Just now" }
        if s < 3600 { return "\(Int(s/60))m ago" }
        if s < 86400 { return "\(Int(s/3600))h ago" }
        return "\(Int(s/86400))d ago"
    }
}

// MARK: - Streak Tracker

struct StreakState: Codable {
    var currentStreakDays: Int
    var longestStreakDays: Int
    var lastParticipationDate: Date?
    var weeklyStreakCount: Int      // consecutive weeks
    var totalActiveDays: Int

    init() {
        currentStreakDays = 0
        longestStreakDays = 0
        lastParticipationDate = nil
        weeklyStreakCount = 0
        totalActiveDays = 0
    }

    var streakMultiplier: Double {
        // Multiplier caps at 3x after 21 consecutive days
        switch currentStreakDays {
        case 0...2:   return 1.0
        case 3...6:   return 1.25
        case 7...13:  return 1.5
        case 14...20: return 2.0
        default:      return 3.0
        }
    }

    var streakLabel: String {
        if currentStreakDays == 0 { return "Start your streak" }
        if currentStreakDays == 1 { return "1 day streak" }
        return "\(currentStreakDays) day streak"
    }

    mutating func recordParticipation(on date: Date = Date()) -> Bool {
        // Returns true if this is a new day's first participation
        let calendar = Calendar.current
        guard let last = lastParticipationDate else {
            lastParticipationDate = date
            currentStreakDays = 1
            totalActiveDays = 1
            longestStreakDays = max(longestStreakDays, 1)
            return true
        }

        let daysSinceLast = calendar.dateComponents([.day], from: last, to: date).day ?? 0

        if daysSinceLast == 0 {
            return false  // same day, no update
        } else if daysSinceLast == 1 {
            currentStreakDays += 1
            longestStreakDays = max(longestStreakDays, currentStreakDays)
        } else {
            currentStreakDays = 1  // streak broken, restart
        }

        totalActiveDays += 1
        lastParticipationDate = date
        return true
    }
}

// MARK: - Milestone Definitions

struct Milestone: Identifiable, Codable {
    let id: String
    let title: String
    let description: String
    let icon: String
    let requiredPoints: Int
    var achievedAt: Date?

    var isAchieved: Bool { achievedAt != nil }

    static let all: [Milestone] = [
        Milestone(id: "first_signal",      title: "First Signal",         description: "Contributed your first sensor reading to the network.",                      icon: "dot.radiowaves.left.and.right",    requiredPoints: 1),
        Milestone(id: "first_anomaly",     title: "Anomaly Detected",     description: "Your device detected its first environmental anomaly.",                      icon: "exclamationmark.triangle",          requiredPoints: 0),  // event-triggered
        Milestone(id: "hundred_club",      title: "100 Club",             description: "Contributed 100 signals to the global network.",                             icon: "checkmark.seal",                    requiredPoints: 100),
        Milestone(id: "week_one",          title: "Week One",             description: "Active for 7 consecutive days.",                                             icon: "calendar.badge.checkmark",          requiredPoints: 0),  // streak-triggered
        Milestone(id: "first_event",       title: "Event Contributor",    description: "Your signals contributed to a confirmed global environmental event.",         icon: "globe.americas.fill",               requiredPoints: 0),  // event-triggered
        Milestone(id: "thousand_points",   title: "1K Network",           description: "Earned 1,000 contribution points.",                                          icon: "star.circle",                       requiredPoints: 1000),
        Milestone(id: "month_streak",      title: "Month Strong",         description: "Active for 30 consecutive days.",                                            icon: "flame",                             requiredPoints: 0),  // streak-triggered
        Milestone(id: "ten_thousand",      title: "10K Contributor",      description: "Earned 10,000 contribution points.",                                         icon: "star.circle.fill",                  requiredPoints: 10000),
        Milestone(id: "seismic_contrib",   title: "Seismic Sentinel",     description: "Contributed to 3 confirmed seismic event detections.",                       icon: "waveform.path.ecg.rectangle",       requiredPoints: 0),  // count-triggered
        Milestone(id: "storm_contrib",     title: "Storm Watcher",        description: "Contributed to 3 confirmed storm system detections.",                        icon: "hurricane",                         requiredPoints: 0),  // count-triggered
        Milestone(id: "founding_member",   title: "Founding Member",      description: "Joined WorldPulse in its first year of operation.",                          icon: "crown",                             requiredPoints: 0),  // time-triggered
        Milestone(id: "hundred_thousand",  title: "100K Contributor",     description: "Earned 100,000 contribution points. You are the network.",                   icon: "globe",                             requiredPoints: 100000),
    ]
}

// MARK: - Contribution Score Manager

@MainActor
class ContributionScoreManager: ObservableObject {

    static let shared = ContributionScoreManager()

    // MARK: Published State

    @Published var totalPoints: Int = 0
    @Published var weeklyPoints: Int = 0
    @Published var monthlyPoints: Int = 0
    @Published var recentEvents: [ScoreEvent] = []
    @Published var streak: StreakState = StreakState()
    @Published var milestones: [Milestone] = Milestone.all
    @Published var confirmedEventCount: Int = 0      // # of global events contributed to
    @Published var seismicContributions: Int = 0
    @Published var stormContributions: Int = 0

    // MARK: Derived Properties

    var level: ContributionLevel {
        ContributionLevel.forPoints(totalPoints)
    }

    var nextLevel: ContributionLevel? {
        ContributionLevel.next(after: level)
    }

    var progressToNextLevel: Double {
        guard let next = nextLevel else { return 1.0 }
        let range = Double(next.requiredPoints - level.requiredPoints)
        let progress = Double(totalPoints - level.requiredPoints)
        return max(0, min(1, progress / range))
    }

    var achievedMilestones: [Milestone] {
        milestones.filter { $0.isAchieved }.sorted { $0.achievedAt ?? Date() > $1.achievedAt ?? Date() }
    }

    var pendingMilestones: [Milestone] {
        milestones.filter { !$0.isAchieved }
    }

    // Honest, specific impact language
    var impactSummary: String {
        if confirmedEventCount == 0 {
            return "Your sensors are active and contributing to the network."
        } else if confirmedEventCount == 1 {
            return "Your signals contributed to 1 confirmed environmental event."
        } else {
            return "Your signals contributed to \(confirmedEventCount) confirmed environmental events."
        }
    }

    private var pendingSaveCount = 0

    // MARK: Storage Keys
    private let pointsKey    = "wp_score_total_v2"
    private let eventsKey    = "wp_score_events_v2"
    private let streakKey    = "wp_score_streak_v2"
    private let milestonesKey = "wp_score_milestones_v2"
    private let weekKey      = "wp_score_week_v2"
    private let monthKey     = "wp_score_month_v2"

    // MARK: Init

    init() {
        loadPersistedState()
        checkFoundingMemberStatus()
        resetPeriodicCountersIfNeeded()
        // Save on app background so no data is lost
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.saveState()
            }
        }
    }

    // MARK: - Core Scoring API

    /// Called by SensorOrchestrator for every sensor reading
    func recordReading(type: ScoreEventType, gridCell: GridCell? = nil) {
        // Check if this is a new day for streak purposes
        let isNewDay = streak.recordParticipation()
        if isNewDay {
            award(.dailyParticipation, context: "Daily participation bonus")
            checkWeeklyStreak()
            checkMonthlyMilestone()
        }

        // Award points with streak multiplier applied
        award(type, gridCell: gridCell)
    }

    /// Called when a global event is confirmed by cross-device correlation
    func recordConfirmedEvent(type: ScoreEventType, eventDescription: String, gridCell: GridCell? = nil) {
        confirmedEventCount += 1

        // Track specific event types for milestone purposes
        switch type {
        case .seismicEventConfirmed:
            seismicContributions += 1
            checkSeismicMilestone()
        case .stormSystemConfirmed:
            stormContributions += 1
            checkStormMilestone()
        default:
            break
        }

        // Award high-value confirmed event points
        award(type, context: eventDescription, gridCell: gridCell)

        // Check for first event milestone
        if confirmedEventCount == 1 {
            unlockMilestone("first_event")
        }

        saveState()
    }

    // MARK: - Internal Award Logic

    private func award(_ type: ScoreEventType, context: String = "", gridCell: GridCell? = nil) {
        let multiplier = type.basePoints > 1 ? streak.streakMultiplier : 1.0
        let event = ScoreEvent(
            eventType: type,
            multiplier: multiplier,
            context: context.isEmpty ? type.displayName : context,
            gridCell: gridCell
        )

        // Update totals
        totalPoints  += event.totalPoints
        weeklyPoints += event.totalPoints
        monthlyPoints += event.totalPoints

        // Add to recent events (keep last 100)
        recentEvents.insert(event, at: 0)
        if recentEvents.count > 100 { recentEvents.removeLast() }

        // Check point-based milestones
        checkPointMilestones()

        // Batch saves — only write to disk every 50 events
        pendingSaveCount += 1
        if pendingSaveCount >= 100 {
            saveState()
            pendingSaveCount = 0
        }
    }

    // MARK: - Streak Milestone Checks

    private func checkWeeklyStreak() {
        guard streak.currentStreakDays > 0,
              streak.currentStreakDays.isMultiple(of: 7) else { return }
        streak.weeklyStreakCount += 1
        award(.weeklyStreak, context: "\(streak.currentStreakDays) day streak!")
        if streak.currentStreakDays >= 7 { unlockMilestone("week_one") }
        if streak.currentStreakDays >= 30 { unlockMilestone("month_streak") }
    }

    private func checkMonthlyMilestone() {
        guard streak.totalActiveDays > 0,
              streak.totalActiveDays.isMultiple(of: 30) else { return }
        award(.monthlyMilestone, context: "\(streak.totalActiveDays) total active days!")
    }

    // MARK: - Point Milestone Checks

    private func checkPointMilestones() {
        for i in 0..<milestones.count {
            guard !milestones[i].isAchieved else { continue }
            let m = milestones[i]
            if m.requiredPoints > 0 && totalPoints >= m.requiredPoints {
                milestones[i].achievedAt = Date()
            }
        }
    }

    private func checkSeismicMilestone() {
        if seismicContributions >= 3 { unlockMilestone("seismic_contrib") }
    }

    private func checkStormMilestone() {
        if stormContributions >= 3 { unlockMilestone("storm_contrib") }
    }

    private func unlockMilestone(_ id: String) {
        guard let idx = milestones.firstIndex(where: { $0.id == id }),
              !milestones[idx].isAchieved else { return }
        milestones[idx].achievedAt = Date()
    }

    private func checkFoundingMemberStatus() {
        // Founding member: joined before end of 2026
        let cutoff = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        if Date() < cutoff {
            unlockMilestone("founding_member")
        }
    }

    // MARK: - Periodic Reset

    private func resetPeriodicCountersIfNeeded() {
        let now = Date()
        let calendar = Calendar.current

        // Weekly reset
        if let savedWeekDate = UserDefaults.standard.object(forKey: weekKey + "_date") as? Date {
            if !calendar.isDate(savedWeekDate, equalTo: now, toGranularity: .weekOfYear) {
                weeklyPoints = 0
                UserDefaults.standard.set(now, forKey: weekKey + "_date")
            }
        } else {
            UserDefaults.standard.set(now, forKey: weekKey + "_date")
        }

        // Monthly reset
        if let savedMonthDate = UserDefaults.standard.object(forKey: monthKey + "_date") as? Date {
            if !calendar.isDate(savedMonthDate, equalTo: now, toGranularity: .month) {
                monthlyPoints = 0
                UserDefaults.standard.set(now, forKey: monthKey + "_date")
            }
        } else {
            UserDefaults.standard.set(now, forKey: monthKey + "_date")
        }
    }

    // MARK: - Persistence

    private func saveState() {
        UserDefaults.standard.set(totalPoints, forKey: pointsKey)
        UserDefaults.standard.set(weeklyPoints, forKey: weekKey)
        UserDefaults.standard.set(monthlyPoints, forKey: monthKey)
        UserDefaults.standard.set(confirmedEventCount, forKey: "wp_confirmed_events_v2")
        UserDefaults.standard.set(seismicContributions, forKey: "wp_seismic_contrib_v2")
        UserDefaults.standard.set(stormContributions, forKey: "wp_storm_contrib_v2")

        if let streakData = try? JSONEncoder().encode(streak) {
            UserDefaults.standard.set(streakData, forKey: streakKey)
        }
        if let milestonesData = try? JSONEncoder().encode(milestones) {
            UserDefaults.standard.set(milestonesData, forKey: milestonesKey)
        }

        // Keep last 50 events in storage
        let toSave = Array(recentEvents.prefix(50))
        if let eventsData = try? JSONEncoder().encode(toSave) {
            UserDefaults.standard.set(eventsData, forKey: eventsKey)
        }
    }

    private func loadPersistedState() {
        totalPoints   = UserDefaults.standard.integer(forKey: pointsKey)
        weeklyPoints  = UserDefaults.standard.integer(forKey: weekKey)
        monthlyPoints = UserDefaults.standard.integer(forKey: monthKey)
        confirmedEventCount = UserDefaults.standard.integer(forKey: "wp_confirmed_events_v2")
        seismicContributions = UserDefaults.standard.integer(forKey: "wp_seismic_contrib_v2")
        stormContributions = UserDefaults.standard.integer(forKey: "wp_storm_contrib_v2")

        if let d = UserDefaults.standard.data(forKey: streakKey),
           let s = try? JSONDecoder().decode(StreakState.self, from: d) {
            streak = s
        }
        if let d = UserDefaults.standard.data(forKey: milestonesKey),
           let m = try? JSONDecoder().decode([Milestone].self, from: d) {
            milestones = m
        }
        if let d = UserDefaults.standard.data(forKey: eventsKey),
           let e = try? JSONDecoder().decode([ScoreEvent].self, from: d) {
            recentEvents = e
        }
    }
}

// MARK: - Contribution Levels

struct ContributionLevel: Equatable {
    let name: String
    let icon: String
    let requiredPoints: Int
    let color: String

    static let all: [ContributionLevel] = [
        ContributionLevel(name: "Observer",    icon: "eye",                    requiredPoints: 0,       color: "gray"),
        ContributionLevel(name: "Sensor",      icon: "dot.radiowaves.right",   requiredPoints: 100,     color: "blue"),
        ContributionLevel(name: "Contributor", icon: "waveform",               requiredPoints: 500,     color: "cyan"),
        ContributionLevel(name: "Monitor",     icon: "antenna.radiowaves.left.and.right", requiredPoints: 2000, color: "green"),
        ContributionLevel(name: "Sentinel",    icon: "shield",                 requiredPoints: 10000,   color: "yellow"),
        ContributionLevel(name: "Guardian",    icon: "globe.americas.fill",    requiredPoints: 50000,   color: "orange"),
        ContributionLevel(name: "Architect",   icon: "network",                requiredPoints: 200000,  color: "purple"),
    ]

    static func forPoints(_ points: Int) -> ContributionLevel {
        all.last(where: { points >= $0.requiredPoints }) ?? all[0]
    }

    static func next(after current: ContributionLevel) -> ContributionLevel? {
        guard let idx = all.firstIndex(of: current), idx + 1 < all.count else { return nil }
        return all[idx + 1]
    }
}