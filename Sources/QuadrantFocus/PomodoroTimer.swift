import Foundation
import Observation
import SwiftUI

enum PomodoroPhase: String {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Break"
        case .longBreak: "Long break"
        }
    }

    var isBreak: Bool { self != .focus }

    var tint: Color {
        Palette.accent  // yellow on the dark focus dial, blue on the white break dial
    }
}

/// Pomodoro engine. Keeps the absolute end time rather than counting ticks,
/// so the countdown stays correct across sleep and busy main threads.
@MainActor
@Observable
final class PomodoroTimer {
    enum RunState: Equatable {
        case idle
        case running(end: Date)
        case paused(remaining: TimeInterval)
    }

    private(set) var phase: PomodoroPhase = .focus { didSet { reportFocusRunning() } }
    private(set) var runState: RunState = .idle { didSet { reportFocusRunning() } }
    /// Focus sessions finished since the last long break.
    private(set) var completedInCycle = 0
    /// Length of the current phase, including any "+5 min" added.
    private(set) var phaseTotal: TimeInterval
    private(set) var now = Date()

    var focusMinutes: Int { didSet { settingsChanged() } }
    var shortBreakMinutes: Int { didSet { settingsChanged() } }
    var longBreakMinutes: Int { didSet { settingsChanged() } }
    var sessionsBeforeLongBreak: Int { didSet { settingsChanged() } }
    var autoStartBreaks: Bool { didSet { settingsChanged() } }
    var autoStartFocus: Bool { didSet { settingsChanged() } }
    var playSound: Bool { didSet { settingsChanged() } }

    /// Called when a phase runs out on its own (not when skipped): (finished, next).
    @ObservationIgnored var onPhaseFinished: ((PomodoroPhase, PomodoroPhase) -> Void)?
    /// Called whenever the phase changes, including skips.
    @ObservationIgnored var onPhaseChanged: ((PomodoroPhase) -> Void)?
    /// Called when "the focus timer is running" turns on or off (for the focus history).
    @ObservationIgnored var onFocusRunningChanged: ((Bool) -> Void)?
    @ObservationIgnored private var lastReportedFocusRunning = false
    @ObservationIgnored private var ticker: Timer?

    private enum Key {
        static let focus = "focusMinutes"
        static let shortBreak = "shortBreakMinutes"
        static let longBreak = "longBreakMinutes"
        static let sessions = "sessionsBeforeLongBreak"
        static let autoBreaks = "autoStartBreaks"
        static let autoFocus = "autoStartFocus"
        static let sound = "playSound"
    }

    init() {
        let d = UserDefaults.standard
        let focus = d.object(forKey: Key.focus) as? Int ?? 25
        focusMinutes = focus
        shortBreakMinutes = d.object(forKey: Key.shortBreak) as? Int ?? 5
        longBreakMinutes = d.object(forKey: Key.longBreak) as? Int ?? 15
        sessionsBeforeLongBreak = d.object(forKey: Key.sessions) as? Int ?? 4
        autoStartBreaks = d.object(forKey: Key.autoBreaks) as? Bool ?? true
        autoStartFocus = d.object(forKey: Key.autoFocus) as? Bool ?? false
        playSound = d.object(forKey: Key.sound) as? Bool ?? false
        phaseTotal = TimeInterval(focus * 60)
    }

    // MARK: Derived state

    var isActive: Bool { runState != .idle }

    var isRunning: Bool {
        if case .running = runState { return true }
        return false
    }

    var isFocusRunning: Bool { phase == .focus && isRunning }

    var remaining: TimeInterval {
        switch runState {
        case .idle: phaseTotal
        case .running(let end): max(0, end.timeIntervalSince(now))
        case .paused(let remaining): remaining
        }
    }

    var progress: Double {
        guard phaseTotal > 0 else { return 0 }
        return min(1, max(0, 1 - remaining / phaseTotal))
    }

    var remainingText: String {
        let seconds = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    var nextPhase: PomodoroPhase {
        if phase.isBreak { return .focus }
        return completedInCycle + 1 >= sessionsBeforeLongBreak ? .longBreak : .shortBreak
    }

    func duration(of phase: PomodoroPhase) -> TimeInterval {
        switch phase {
        case .focus: TimeInterval(focusMinutes * 60)
        case .shortBreak: TimeInterval(shortBreakMinutes * 60)
        case .longBreak: TimeInterval(longBreakMinutes * 60)
        }
    }

    // MARK: Actions

    func toggle() {
        switch runState {
        case .idle: start()
        case .running: pause()
        case .paused: resume()
        }
    }

    func start() {
        now = Date()
        phaseTotal = duration(of: phase)
        runState = .running(end: now.addingTimeInterval(phaseTotal))
        startTicker()
    }

    func pause() {
        guard case .running(let end) = runState else { return }
        now = Date()
        runState = .paused(remaining: max(0, end.timeIntervalSince(now)))
        stopTicker()
    }

    func resume() {
        guard case .paused(let remaining) = runState else { return }
        now = Date()
        runState = .running(end: now.addingTimeInterval(remaining))
        startTicker()
    }

    /// Puts the current phase back to its full length without starting it.
    func reset() {
        stopTicker()
        runState = .idle
        phaseTotal = duration(of: phase)
    }

    func skip() {
        advance(natural: false)
    }

    func addFiveMinutes() {
        switch runState {
        case .idle:
            return
        case .running(let end):
            runState = .running(end: end.addingTimeInterval(300))
        case .paused(let remaining):
            runState = .paused(remaining: remaining + 300)
        }
        phaseTotal += 300
    }

    func tick() {
        now = Date()
        if case .running(let end) = runState, now >= end {
            advance(natural: true)
        }
    }

    // MARK: Internals

    private func advance(natural: Bool) {
        let finished = phase
        stopTicker()

        if phase == .focus {
            if natural { completedInCycle += 1 }
            phase = completedInCycle >= sessionsBeforeLongBreak ? .longBreak : .shortBreak
        } else {
            if phase == .longBreak { completedInCycle = 0 }
            phase = .focus
        }

        runState = .idle
        phaseTotal = duration(of: phase)
        if phase.isBreak ? autoStartBreaks : autoStartFocus {
            start()
        }
        onPhaseChanged?(phase)
        if natural {
            onPhaseFinished?(finished, phase)
        }
    }

    private func reportFocusRunning() {
        let running = isFocusRunning
        guard running != lastReportedFocusRunning else { return }
        lastReportedFocusRunning = running
        onFocusRunningChanged?(running)
    }

    private func startTicker() {
        stopTicker()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func settingsChanged() {
        let d = UserDefaults.standard
        d.set(focusMinutes, forKey: Key.focus)
        d.set(shortBreakMinutes, forKey: Key.shortBreak)
        d.set(longBreakMinutes, forKey: Key.longBreak)
        d.set(sessionsBeforeLongBreak, forKey: Key.sessions)
        d.set(autoStartBreaks, forKey: Key.autoBreaks)
        d.set(autoStartFocus, forKey: Key.autoFocus)
        d.set(playSound, forKey: Key.sound)
        if runState == .idle {
            phaseTotal = duration(of: phase)
        }
    }
}
