import Foundation

/// The time ranges the stats window can show.
enum StatsRange: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month", year = "Year"
    var id: Self { self }

    /// The calendar unit one whole range covers.
    var periodUnit: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// The calendar unit one bar covers.
    var barUnit: Calendar.Component {
        switch self {
        case .day: .hour
        case .week, .month: .day
        case .year: .month
        }
    }

    /// Day bars are measured in minutes, the rest in hours.
    var usesMinutes: Bool { self == .day }
}

struct StatsBar: Identifiable, Equatable {
    let start: Date
    let end: Date
    let seconds: TimeInterval
    var id: Date { start }
}

/// Everything the stats window shows for one range and period.
struct StatsSnapshot {
    let range: StatsRange
    let period: DateInterval
    let bars: [StatsBar]
    let total: TimeInterval
    let previousTotal: TimeInterval
    let sessionsFinished: Int
    /// Days in this period (since history began, up to today) with at least the goal's hours of focus.
    let goalDaysMet: Int
    let goalDaysCounted: Int
    let longestStreak: Int
    /// Focus so far on the last counted day (today, for the current period).
    let lastDayFocus: TimeInterval
    /// Bar with the most focus (for Day: an hour; otherwise a day).
    let best: StatsBar?

    /// Change vs the previous period, or nil when there's nothing to compare against.
    var change: Double? {
        guard previousTotal > 0 else { return nil }
        return (total - previousTotal) / previousTotal
    }
}

enum FocusStats {
    /// Weeks start on Monday in the stats, whatever the system setting.
    static var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }

    static func period(_ range: StatsRange, containing date: Date, calendar: Calendar = calendar) -> DateInterval {
        calendar.dateInterval(of: range.periodUnit, for: date) ?? DateInterval(start: date, duration: 0)
    }

    /// Moves a date by whole periods (e.g. -1 = the previous week).
    static func shift(_ date: Date, _ range: StatsRange, by count: Int, calendar: Calendar = calendar) -> Date {
        calendar.date(byAdding: range.periodUnit, value: count, to: date) ?? date
    }

    /// Seconds of focus that fall inside `interval`.
    static func focusSeconds(in interval: DateInterval, segments: [FocusSegment]) -> TimeInterval {
        segments.reduce(0) { sum, segment in
            let start = max(segment.start, interval.start)
            let end = min(segment.end, interval.end)
            return end > start ? sum + end.timeIntervalSince(start) : sum
        }
    }

    static func bars(for range: StatsRange, period: DateInterval, segments: [FocusSegment],
                     calendar: Calendar = calendar) -> [StatsBar] {
        var bars: [StatsBar] = []
        var start = period.start
        while start < period.end {
            guard let next = calendar.date(byAdding: range.barUnit, value: 1, to: start) else { break }
            let end = min(next, period.end)
            let seconds = focusSeconds(in: DateInterval(start: start, end: end), segments: segments)
            bars.append(StatsBar(start: start, end: end, seconds: seconds))
            start = next
        }
        return bars
    }

    /// Longest run of days in a row with at least one finished focus session.
    static func longestStreak(sessions: [Date], calendar: Calendar = calendar) -> Int {
        let days = Set(sessions.map { calendar.startOfDay(for: $0) }).sorted()
        var best = 0, current = 0
        var previous: Date?
        for day in days {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previous = day
        }
        return best
    }

    static func snapshot(range: StatsRange, anchor: Date, now: Date,
                         segments: [FocusSegment], sessions: [Date],
                         firstDay: Date, dailyGoalSeconds: TimeInterval,
                         calendar: Calendar = calendar) -> StatsSnapshot {
        let period = Self.period(range, containing: anchor, calendar: calendar)
        let previous = Self.period(range, containing: shift(anchor, range, by: -1, calendar: calendar), calendar: calendar)
        let bars = Self.bars(for: range, period: period, segments: segments, calendar: calendar)
        let total = bars.reduce(0) { $0 + $1.seconds }

        // Best hour (Day view) or best day (other views).
        let best: StatsBar?
        if range == .year {
            var dayStart = period.start
            var top: StatsBar?
            while dayStart < period.end {
                guard let next = calendar.date(byAdding: .day, value: 1, to: dayStart) else { break }
                let seconds = focusSeconds(in: DateInterval(start: dayStart, end: next), segments: segments)
                if seconds > (top?.seconds ?? 0) { top = StatsBar(start: dayStart, end: next, seconds: seconds) }
                dayStart = next
            }
            best = top
        } else {
            best = bars.max { $0.seconds < $1.seconds }.flatMap { $0.seconds > 0 ? $0 : nil }
        }

        let inPeriod = sessions.filter { period.contains($0) && $0 < period.end }

        // Daily goal: count days from max(period start, first day) through min(period end, today).
        var met = 0, counted = 0
        var lastDayFocus: TimeInterval = 0
        var day = max(period.start, calendar.startOfDay(for: firstDay))
        let lastDay = min(period.end, calendar.startOfDay(for: now).addingTimeInterval(1))
        while day < lastDay {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            counted += 1
            lastDayFocus = focusSeconds(in: DateInterval(start: day, end: next), segments: segments)
            if dailyGoalSeconds > 0, lastDayFocus >= dailyGoalSeconds { met += 1 }
            day = next
        }

        return StatsSnapshot(
            range: range, period: period, bars: bars, total: total,
            previousTotal: focusSeconds(in: previous, segments: segments),
            sessionsFinished: inPeriod.count,
            goalDaysMet: met, goalDaysCounted: counted,
            longestStreak: longestStreak(sessions: sessions, calendar: calendar),
            lastDayFocus: lastDayFocus,
            best: best
        )
    }

    /// "4h 20m", "35m", "0m".
    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
