import AppKit
import Charts
import SwiftUI

/// What the stats window is looking at: range, which period, and the bar under the mouse.
@MainActor
@Observable
final class StatsModel {
    var range: StatsRange = .day { didSet { hovered = nil } }
    /// Any date inside the period being shown.
    var anchor = Date()
    var hovered: Date?

    func step(_ count: Int) {
        anchor = FocusStats.shift(anchor, range, by: count)
        hovered = nil
    }

    func goToNow() {
        anchor = Date()
        hovered = nil
    }
}

// MARK: - Window

/// The Focus Stats window. While it's open the app shows in the Dock, so it can go full screen.
@MainActor
final class StatsWindowController: NSObject, NSWindowDelegate {
    private let log: FocusLog
    private let today: TodayModel
    private let model = StatsModel()
    private var window: NSWindow?

    init(log: FocusLog, today: TodayModel) {
        self.log = log
        self.today = today
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "Focus Stats"
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(Palette.ink)
            window.minSize = NSSize(width: 760, height: 520)
            window.collectionBehavior = [.fullScreenPrimary]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: StatsView(log: log, today: today, model: model))
            window.center()
            window.setFrameAutosaveName("FocusStatsWindow")
            self.window = window
        }
        model.goToNow()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a menu-bar-only app.
        NSApp.setActivationPolicy(.accessory)
    }
}

// MARK: - View

struct StatsView: View {
    let log: FocusLog
    let today: TodayModel
    @Bindable var model: StatsModel
    /// Fixed time for previews; nil = live clock.
    var fixedNow: Date? = nil

    var body: some View {
        if let fixedNow {
            content(now: fixedNow)
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                content(now: context.date)
            }
        }
    }

    private func content(now: Date) -> some View {
        let snap = FocusStats.snapshot(
            range: model.range, anchor: model.anchor, now: now,
            segments: log.allSegments(now: now), sessions: log.finishedSessions,
            firstDay: log.firstDay, dailyGoalSeconds: today.dailyGoalSeconds
        )
        let isCurrent = snap.period.contains(now)
        return VStack(alignment: .leading, spacing: 28) {
            topBar(snap: snap, now: now, isCurrent: isCurrent)
            headline(snap: snap)
            chart(snap: snap)
                .frame(minHeight: 240)
            summary(snap: snap)
        }
        .padding(.horizontal, 44)
        .padding(.top, 44)
        .padding(.bottom, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.ink)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Top bar

    private func topBar(snap: StatsSnapshot, now: Date, isCurrent: Bool) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("FOCUS")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(Palette.yellow)
                Text(periodTitle(snap.period, now: now))
                    .font(.system(size: 26, weight: .semibold))
            }
            Spacer()
            rangePicker

            HStack(spacing: 6) {
                navButton("chevron.left") { model.step(-1) }
                navButton("chevron.right") { model.step(1) }
                    .disabled(isCurrent)
                    .opacity(isCurrent ? 0.35 : 1)
                Button("Now") { model.goToNow() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12).frame(height: 28)
                    .background(Capsule().fill(Palette.midnight))
                    .disabled(isCurrent)
                    .opacity(isCurrent ? 0.35 : 1)
            }
        }
    }

    /// Day / Week / Month / Year switch, like the Stocks app.
    private var rangePicker: some View {
        HStack(spacing: 2) {
            ForEach(StatsRange.allCases) { range in
                let selected = model.range == range
                Text(range.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Palette.ink : Color.white.opacity(0.7))
                    .frame(width: 68, height: 26)
                    .background(Capsule().fill(selected ? Palette.yellow : Color.clear))
                    .contentShape(Capsule())
                    .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { model.range = range } }
            }
        }
        .padding(3)
        .background(Capsule().fill(Palette.midnight))
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Palette.midnight))
        }
        .buttonStyle(.plain)
    }

    // MARK: Headline (big number, like a stock price)

    private func headline(snap: StatsSnapshot) -> some View {
        let hoveredBar = model.hovered.flatMap { date in snap.bars.first { $0.start <= date && date < $0.end } }
        return VStack(alignment: .leading, spacing: 6) {
            Text(FocusStats.durationText(hoveredBar?.seconds ?? snap.total))
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            if let hoveredBar {
                Text(barLabel(hoveredBar, range: snap.range))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            } else if let change = snap.change {
                let up = change >= 0
                Text("\(up ? "▲" : "▼") \(Int((abs(change) * 100).rounded()))%  vs the \(snap.range.rawValue.lowercased()) before")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(up ? Palette.yellow : Color.white.opacity(0.6))
            } else {
                Text("Nothing to compare with the \(snap.range.rawValue.lowercased()) before")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    // MARK: Chart

    private func chart(snap: StatsSnapshot) -> some View {
        let range = snap.range
        let values = snap.bars.map { value($0.seconds, range) }
        let top = max(values.max() ?? 0, range.usesMinutes ? 60 : 1)
        let hovered = model.hovered.flatMap { date in snap.bars.first { $0.start <= date && date < $0.end } }
        // One category per bar (e.g. "9 AM", "Tue", "14", "Mar"), so labels sit exactly under their bars.
        let keys = snap.bars.map { axisKey($0.start, range) }

        return Chart(Array(zip(snap.bars, keys)), id: \.0.id) { bar, key in
            BarMark(
                x: .value("Time", key),
                y: .value("Focus", value(bar.seconds, range)),
                width: .ratio(0.7)
            )
            .cornerRadius(4)
            .foregroundStyle(hovered == nil || hovered == bar ? Palette.yellow : Palette.yellow.opacity(0.35))
        }
        .chartXScale(domain: keys)
        .chartYScale(domain: 0...(top * 1.08))
        .chartXAxis {
            // Day has 24 bars: label every 2nd hour so they don't crowd.
            let every = range == .day ? 2 : 1
            AxisMarks { mark in
                AxisValueLabel {
                    if mark.index % every == 0, let key = mark.as(String.self) {
                        Text(key).foregroundStyle(Color.white.opacity(0.55))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { mark in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                AxisValueLabel {
                    if let v = mark.as(Double.self) {
                        Text(range.usesMinutes ? "\(Int(v))m" : (v == v.rounded() ? "\(Int(v))h" : String(format: "%.1fh", v)))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot.background(Palette.midnight.opacity(0.35))
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard let plot = proxy.plotFrame else { return }
                            let x = location.x - geo[plot].origin.x
                            let key = proxy.value(atX: x, as: String.self)
                            model.hovered = key.flatMap { k in keys.firstIndex(of: k) }.map { snap.bars[$0].start }
                        case .ended:
                            model.hovered = nil
                        }
                    }
            }
        }
        .animation(.easeOut(duration: 0.25), value: snap.bars)
    }

    private func value(_ seconds: TimeInterval, _ range: StatsRange) -> Double {
        range.usesMinutes ? seconds / 60 : seconds / 3600
    }

    /// The label for a bar starting at `date`.
    private func axisKey(_ date: Date, _ range: StatsRange) -> String {
        switch range {
        case .day: date.formatted(.dateTime.hour())
        case .week: date.formatted(.dateTime.weekday(.abbreviated))
        case .month: date.formatted(.dateTime.day())
        case .year: date.formatted(.dateTime.month(.abbreviated))
        }
    }

    // MARK: Summary cards

    private func summary(snap: StatsSnapshot) -> some View {
        let goalValue: String
        if snap.goalDaysCounted == 0 {
            goalValue = "–"
        } else if snap.range == .day {
            let left = today.dailyGoalSeconds - snap.lastDayFocus
            goalValue = left <= 0 ? "Met" : "\(FocusStats.durationText(left)) to go"
        } else {
            goalValue = snap.goalDaysMet == 1 ? "1 day" : "\(snap.goalDaysMet) days"
        }
        let bestTitle = snap.range == .day ? "Best hour" : "Best day"
        let bestDetail: String = snap.best.map { best in
            snap.range == .day
                ? best.start.formatted(.dateTime.hour())
                : best.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        } ?? "No focus yet"

        return HStack(spacing: 14) {
            card("Sessions finished", "\(snap.sessionsFinished)", "Full focus sessions")
            card("Daily goal", goalValue, snap.range == .day
                 ? "Goal: \(today.dailyGoalHours)h of focus a day"
                 : "Days with \(today.dailyGoalHours)h+ of focus")
            card("Longest streak", "\(snap.longestStreak) \(snap.longestStreak == 1 ? "day" : "days")", "All time")
            card(bestTitle, snap.best.map { FocusStats.durationText($0.seconds) } ?? "–", bestDetail)
        }
    }

    private func card(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.midnight))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.blue.opacity(0.6), lineWidth: 1))
    }

    // MARK: Labels

    private func periodTitle(_ period: DateInterval, now: Date) -> String {
        let cal = FocusStats.calendar
        switch model.range {
        case .day:
            if cal.isDate(period.start, inSameDayAs: now) { return "Today" }
            if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(period.start, inSameDayAs: y) { return "Yesterday" }
            return period.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        case .week:
            if period.contains(now) { return "This week" }
            let last = period.end.addingTimeInterval(-1)
            return "\(period.start.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day()))"
        case .month:
            return period.start.formatted(.dateTime.month(.wide).year())
        case .year:
            return period.start.formatted(.dateTime.year())
        }
    }

    private func barLabel(_ bar: StatsBar, range: StatsRange) -> String {
        switch range {
        case .day:
            "\(bar.start.formatted(.dateTime.hour())) – \(bar.end.formatted(.dateTime.hour()))"
        case .week, .month:
            bar.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        case .year:
            bar.start.formatted(.dateTime.month(.wide).year())
        }
    }
}
