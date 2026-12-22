import Foundation
import Observation

// MARK: - Today: intention, daily goal, streak

@MainActor
@Observable
final class TodayModel {
    /// What you're working on today. Cleared when the day changes.
    var intention: String {
        didSet {
            defaults.set(intention, forKey: Key.intention)
            defaults.set(Self.dayString(Date()), forKey: Key.intentionDay)
        }
    }

    /// Daily goal: hours of focus (every minute the focus timer runs counts).
    var dailyGoalHours: Int {
        didSet { defaults.set(dailyGoalHours, forKey: Key.goalHours) }
    }

    /// Where today's focus time comes from. Set by the app at launch.
    @ObservationIgnored weak var focusLog: FocusLog?

    private var countDay: String
    private var storedCount: Int
    private var streakLastDay: String
    private var storedStreak: Int

    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Key {
        static let intention = "todayIntention"
        static let intentionDay = "todayIntentionDay"
        static let goalHours = "dailyGoalHours"
        static let countDay = "todayCountDay"
        static let count = "todayCount"
        static let streakDay = "streakLastDay"
        static let streak = "streakCount"
    }

    init() {
        let d = UserDefaults.standard
        let today = Self.dayString(Date())
        intention = d.string(forKey: Key.intentionDay) == today ? (d.string(forKey: Key.intention) ?? "") : ""
        dailyGoalHours = d.object(forKey: Key.goalHours) as? Int ?? 4
        countDay = d.string(forKey: Key.countDay) ?? today
        storedCount = d.integer(forKey: Key.count)
        streakLastDay = d.string(forKey: Key.streakDay) ?? ""
        storedStreak = d.integer(forKey: Key.streak)
    }

    /// Focus sessions finished today.
    var completedToday: Int {
        countDay == Self.dayString(Date()) ? storedCount : 0
    }

    var dailyGoalSeconds: TimeInterval { TimeInterval(dailyGoalHours * 3600) }

    /// Seconds of focus so far today, including a stretch running now.
    func focusToday(now: Date) -> TimeInterval {
        guard let focusLog else { return 0 }
        let day = FocusStats.period(.day, containing: now)
        return FocusStats.focusSeconds(in: day, segments: focusLog.allSegments(now: now))
    }

    func goalProgress(now: Date) -> Double {
        dailyGoalSeconds > 0 ? min(1, focusToday(now: now) / dailyGoalSeconds) : 0
    }

    /// Days in a row with at least one finished focus session (today or up to yesterday).
    var streak: Int {
        let now = Date()
        let today = Self.dayString(now)
        let yesterday = Self.dayString(Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)
        return streakLastDay == today || streakLastDay == yesterday ? storedStreak : 0
    }

    func recordFocusSession() {
        let now = Date()
        let today = Self.dayString(now)
        let yesterday = Self.dayString(Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)

        storedCount = countDay == today ? storedCount + 1 : 1
        countDay = today
        defaults.set(storedCount, forKey: Key.count)
        defaults.set(countDay, forKey: Key.countDay)

        if streakLastDay != today {
            storedStreak = streakLastDay == yesterday ? storedStreak + 1 : 1
            streakLastDay = today
            defaults.set(storedStreak, forKey: Key.streak)
            defaults.set(streakLastDay, forKey: Key.streakDay)
        }
    }

    private static func dayString(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - Break ideas

struct BreakIdea: Equatable {
    let title: String
    let detail: String
    let symbol: String
}

@MainActor
@Observable
final class BreakIdeas {
    static let all: [BreakIdea] = [
        BreakIdea(title: "Stretch", detail: "Roll shoulders, tilt your neck slowly", symbol: "figure.cooldown"),
        BreakIdea(title: "Rest your eyes", detail: "Look 20 ft away for 20 seconds", symbol: "eye"),
        BreakIdea(title: "Drink water", detail: "Refill your glass", symbol: "drop.fill"),
        BreakIdea(title: "Walk around", detail: "Get up and take a short lap", symbol: "figure.walk"),
        BreakIdea(title: "Breathe", detail: "In 4, hold 4, out 4, hold 4", symbol: "wind"),
        BreakIdea(title: "Loosen hands", detail: "Roll wrists, stretch fingers", symbol: "hand.raised.fill"),
        BreakIdea(title: "Fix posture", detail: "Feet flat, shoulders back", symbol: "figure.stand"),
        BreakIdea(title: "Look outside", detail: "Let your eyes rest far away", symbol: "sun.max.fill"),
    ]

    private(set) var current: BreakIdea

    /// Turn the dial to Breaks when a break starts, and back when it ends.
    var showDuringBreaks: Bool {
        didSet { UserDefaults.standard.set(showDuringBreaks, forKey: "showBreakIdeas") }
    }

    init() {
        current = Self.all.randomElement()!
        showDuringBreaks = UserDefaults.standard.object(forKey: "showBreakIdeas") as? Bool ?? true
    }

    /// Picks a different idea from the current one.
    func shuffle() {
        current = Self.all.filter { $0 != current }.randomElement() ?? current
    }
}
