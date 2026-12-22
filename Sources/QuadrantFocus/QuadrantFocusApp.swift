import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
struct QuadrantFocusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(timer: appDelegate.timer, music: appDelegate.music, youtube: appDelegate.youtube, today: appDelegate.today, breaks: appDelegate.breaks, dial: appDelegate.dial, dialController: appDelegate.dialController, openStats: { appDelegate.statsWindow.show() })
        } label: {
            MenuBarLabel(timer: appDelegate.timer, music: appDelegate.music, youtube: appDelegate.youtube)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let timer = PomodoroTimer()
    let dial = DialModel()
    let music = MusicPlayer()
    let youtube = YouTubeMonitor()
    let today = TodayModel()
    let breaks = BreakIdeas()
    let focusLog = FocusLog()
    lazy var statsWindow = StatsWindowController(log: focusLog, today: today)
    lazy var dialController = DialController(
        timer: timer, dial: dial, music: music, youtube: youtube, today: today, breaks: breaks
    )
    /// The quarter that was showing before a break turned the dial to Breaks.
    private var quadrantBeforeBreak: Quadrant?
    private var resumeMusicAfterBreak = false
    private var resumeYouTubeAfterBreak = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        Notifier.setUp()
        today.focusLog = focusLog
        timer.onPhaseFinished = { [weak self] finished, next in
            self?.announce(finished: finished, next: next)
        }
        timer.onFocusRunningChanged = { [weak self] running in
            self?.focusLog.setFocusRunning(running)
        }
        timer.onPhaseChanged = { [weak self] phase in
            self?.handleMusicOnPhaseChange(phase)
            self?.handleBreakIdeas(phase)
        }

        // Never play both at once: YouTube starting pauses the app's sound, and vice versa.
        youtube.onStartedPlaying = { [weak self] in
            guard let self else { return }
            self.music.panel = .youtube
            if self.music.isPlaying { self.music.pause() }
        }
        youtube.onWillPlay = { [weak self] in
            guard let self, self.music.isPlaying else { return }
            self.music.pause()
        }
        music.onWillPlay = { [weak self] in
            self?.youtube.pauseIfPlaying()
        }
        youtube.start()

        dialController.show()
        registerHotKeys()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timer.tick()
                // Sleep doesn't count as focus: pick the history back up from now.
                self.focusLog.setFocusRunning(self.timer.isFocusRunning)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.focusLog.setFocusRunning(false) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        focusLog.setFocusRunning(false)
    }

    private func announce(finished: PomodoroPhase, next: PomodoroPhase) {
        let title: String
        let body: String
        if finished == .focus {
            today.recordFocusSession()
            focusLog.recordFinishedSession()
            title = "Focus session done"
            let idea = "\(breaks.current.title): \(breaks.current.detail.lowercased())."
            body = timer.isRunning
                ? "\(next.title) started. \(idea)"
                : "Time for a \(next.title.lowercased()). \(idea)"
        } else {
            title = "Break's over"
            body = timer.isRunning ? "Focus started." : "Click the dial when you're ready to focus."
        }
        Notifier.post(title: title, body: body)
        if timer.playSound { NSSound(named: "Glass")?.play() }
    }

    private func handleMusicOnPhaseChange(_ phase: PomodoroPhase) {
        if phase.isBreak {
            guard music.pauseDuringBreaks else { return }
            if music.isPlaying {
                music.pause()
                resumeMusicAfterBreak = true
            } else if youtube.isPlaying {
                youtube.pauseIfPlaying()
                resumeYouTubeAfterBreak = true
            }
        } else if resumeMusicAfterBreak {
            resumeMusicAfterBreak = false
            music.play()
        } else if resumeYouTubeAfterBreak {
            resumeYouTubeAfterBreak = false
            if !youtube.isPlaying { youtube.toggle() }
        }
    }

    private func handleBreakIdeas(_ phase: PomodoroPhase) {
        if phase.isBreak {
            breaks.shuffle()
            if breaks.showDuringBreaks && dial.selected != .breaks {
                quadrantBeforeBreak = dial.selected
                dial.select(.breaks)
            }
        } else if let previous = quadrantBeforeBreak {
            quadrantBeforeBreak = nil
            if dial.selected == .breaks { dial.select(previous) }
        }
    }

    private func registerHotKeys() {
        let mods = controlKey | optionKey
        HotKeyCenter.shared.register(keyCode: kVK_RightArrow, modifiers: mods) { [weak self] in
            self?.dial.rotate(by: 1)
        }
        HotKeyCenter.shared.register(keyCode: kVK_LeftArrow, modifiers: mods) { [weak self] in
            self?.dial.rotate(by: -1)
        }
        HotKeyCenter.shared.register(keyCode: kVK_ANSI_P, modifiers: mods) { [weak self] in
            self?.timer.toggle()
        }
        HotKeyCenter.shared.register(keyCode: kVK_ANSI_M, modifiers: mods) { [weak self] in
            guard let self else { return }
            if self.music.panel == .youtube {
                self.youtube.toggle()
            } else {
                self.music.toggle()
            }
        }
    }
}
