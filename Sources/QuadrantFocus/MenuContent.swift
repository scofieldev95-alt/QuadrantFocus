import AppKit
import SwiftUI
import ServiceManagement

struct MenuBarLabel: View {
    let timer: PomodoroTimer
    let music: MusicPlayer
    let youtube: YouTubeMonitor

    var body: some View {
        if timer.isActive {
            Text(timer.remainingText).monospacedDigit()
        } else if music.isPlaying || youtube.isPlaying {
            Image(systemName: "music.note")
        } else {
            Image(systemName: "circle.circle")
        }
    }
}

struct MenuContent: View {
    @Bindable var timer: PomodoroTimer
    @Bindable var music: MusicPlayer
    @Bindable var youtube: YouTubeMonitor
    @Bindable var today: TodayModel
    @Bindable var breaks: BreakIdeas
    @Bindable var dial: DialModel
    let dialController: DialController
    let openStats: () -> Void

    var body: some View {
        Button(primaryTitle) { timer.toggle() }
        Button("Skip to \(timer.nextPhase.title)") { timer.skip() }
        Button("Reset \(timer.phase.title)") { timer.reset() }
            .disabled(!timer.isActive)

        Divider()

        Picker("Focus length", selection: $timer.focusMinutes) {
            ForEach([15, 20, 25, 30, 45, 50, 60], id: \.self) { Text("\($0) min").tag($0) }
        }
        Picker("Short break", selection: $timer.shortBreakMinutes) {
            ForEach([3, 5, 10], id: \.self) { Text("\($0) min").tag($0) }
        }
        Picker("Long break", selection: $timer.longBreakMinutes) {
            ForEach([10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
        }
        Picker("Long break after", selection: $timer.sessionsBeforeLongBreak) {
            ForEach([2, 3, 4, 5, 6], id: \.self) { Text("\($0) sessions").tag($0) }
        }
        Toggle("Start breaks automatically", isOn: $timer.autoStartBreaks)
        Toggle("Start focus automatically after breaks", isOn: $timer.autoStartFocus)
        Toggle("Play a sound when a phase ends", isOn: $timer.playSound)
        Picker("Daily focus goal", selection: $today.dailyGoalHours) {
            ForEach([1, 2, 3, 4, 5, 6, 8], id: \.self) { Text("\($0) h").tag($0) }
        }
        Toggle("Turn to break ideas during breaks", isOn: $breaks.showDuringBreaks)

        Divider()

        Button(music.isPlaying ? "Pause \(music.source.name)" : "Play \(music.source.name)") { music.toggle() }
        Picker("Sound", selection: Binding(get: { music.source }, set: { music.select($0) })) {
            ForEach(MusicSource.all) { source in
                Text(source.name).tag(source)
            }
        }
        Picker("Volume", selection: $music.volume) {
            ForEach(VolumeLevel.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Toggle("Pause music during breaks", isOn: $music.pauseDuringBreaks)

        Divider()

        Toggle("Show YouTube from Chrome", isOn: $youtube.isEnabled)
        Toggle("Skip YouTube ads automatically when possible", isOn: $youtube.autoSkipAds)
            .disabled(!youtube.isEnabled)
        if youtube.notAuthorized {
            Text("Chrome access is off: System Settings › Privacy & Security › Automation")
        }
        if youtube.needsJavaScriptSetting {
            Text("For controls, in Chrome: View › Developer › Allow JavaScript from Apple Events")
        }

        Divider()

        Button("Focus Stats…") { openStats() }

        Divider()

        Toggle("Show dial", isOn: Binding(
            get: { dialController.isShown },
            set: { $0 ? dialController.show() : dialController.hide() }
        ))
        Toggle("Open at login", isOn: Binding(
            get: { SMAppService.mainApp.status == .enabled },
            set: { on in
                do {
                    if on { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                } catch {
                     NSLog("Login item change failed: \(error)")
                }
            }
        ))
        Button("Dock dial in top-right corner") { dialController.moveToDefaultPosition() }
        Picker("Dial transparency", selection: $dial.backgroundOpacity) {
            Text("Solid").tag(0.94)
            Text("Slight").tag(0.85)
            Text("Medium").tag(0.72)
            Text("High").tag(0.55)
        }
        Text("⌃⌥← / ⌃⌥→ rotate · ⌃⌥P timer · ⌃⌥M music")

        Divider()

        Button("Quit QuadrantFocus") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var primaryTitle: String {
        switch timer.runState {
        case .idle: "Start \(timer.phase.title)"
        case .running: "Pause"
        case .paused: "Resume"
        }
    }
}
