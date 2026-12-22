import AppKit
import SwiftUI

/// What the visible quarter shows. Laid out top-trailing so it sits next to the hub.
struct QuadrantContent: View {
    let quadrant: Quadrant
    let timer: PomodoroTimer
    let music: MusicPlayer
    let youtube: YouTubeMonitor
    let today: TodayModel
    let breaks: BreakIdeas

    var body: some View {
        switch quadrant {
        case .timer: TimerQuadrant(timer: timer)
        case .music: MusicQuadrant(music: music, youtube: youtube)
        case .today: TodayQuadrant(today: today, timer: timer)
        case .breaks: BreaksQuadrant(breaks: breaks, timer: timer)
        }
    }
}

struct TimerQuadrant: View {
    let timer: PomodoroTimer

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 5) {
                Text(timer.phase.title.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(timer.phase.tint)
                HStack(spacing: 2) {
                    ForEach(0..<timer.sessionsBeforeLongBreak, id: \.self) { index in
                        Circle()
                            .fill(index < timer.completedInCycle ? timer.phase.tint : Color.primary.opacity(0.2))
                            .frame(width: 4, height: 4)
                    }
                }
            }

            Text(timer.remainingText)
                .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.primary)
                .opacity(timer.runState == .idle ? 0.6 : 1)

            HStack(spacing: 5) {
                IconButton(symbol: "plus", label: "5") { timer.addFiveMinutes() }
                    .disabled(!timer.isActive)
                IconButton(symbol: "arrow.counterclockwise") { timer.reset() }
                    .disabled(!timer.isActive)
                IconButton(symbol: "forward.end.fill") { timer.skip() }
                IconButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", prominent: true) { timer.toggle() }
            }
        }
    }
}

/// Music quarter: a SOUNDS | YOUTUBE switch on top, then the chosen player.
struct MusicQuadrant: View {
    let music: MusicPlayer
    let youtube: YouTubeMonitor

    static let soundsTint = Palette.accent
    static let youtubeTint = Palette.text

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 7) {
                tab("SOUNDS", .sounds, Self.soundsTint)
                tab("YOUTUBE", .youtube, Self.youtubeTint)
            }
            if music.panel == .youtube {
                YouTubePlayerView(youtube: youtube)
            } else {
                SoundsPlayerView(music: music)
            }
        }
    }

    private func tab(_ title: String, _ panel: MusicPanel, _ tint: Color) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(music.panel == panel ? tint : Color.primary.opacity(0.35))
            .contentShape(Rectangle())
            .onTapGesture { music.panel = panel }
    }
}

struct SoundsPlayerView: View {
    let music: MusicPlayer

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(music.source.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Text(music.subtitle)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(music.errorText == nil ? Color.primary.opacity(0.6) : .orange)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.bottom, 2)
            HStack(spacing: 5) {
                IconButton(symbol: music.volume.symbol) { music.volume = music.volume.next }
                IconButton(symbol: "backward.fill") { music.previous() }
                IconButton(symbol: "forward.fill") { music.next() }
                IconButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", prominent: true) { music.toggle() }
            }
        }
    }
}

struct YouTubePlayerView: View {
    let youtube: YouTubeMonitor

    private var title: String {
        if !youtube.isEnabled { return "Turned off" }
        return youtube.video?.title ?? "No video"
    }

    private var subtitle: String {
        guard youtube.isEnabled else { return "Turn on in the menu bar" }
        guard let video = youtube.video else {
            return youtube.notAuthorized ? "Allow Chrome access" : "Open one in Chrome"
        }
        if video.state == .noJavaScript { return "Turn on JS in Chrome" }
        if video.isAd { return video.canSkipAd ? "Ad · you can skip" : "Ad playing" }
        return video.state == .playing ? "Playing in Chrome" : "Paused in Chrome"
    }

    private var warns: Bool {
        youtube.notAuthorized || youtube.needsJavaScriptSetting
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(warns ? .orange : Color.primary.opacity(0.6))
                .lineLimit(1)
                .padding(.bottom, 2)
            HStack(spacing: 5) {
                if youtube.video?.isAd == true {
                    IconButton(symbol: "forward.fill", label: " Skip") { youtube.skipAd() }
                        .disabled(youtube.video?.canSkipAd != true)
                } else {
                    IconButton(symbol: "backward.end.fill") { youtube.restart() }
                    IconButton(symbol: "forward.end.fill") { youtube.next() }
                }
                IconButton(symbol: youtube.isPlaying ? "pause.fill" : "play.fill", prominent: true) { youtube.toggle() }
            }
            .disabled(youtube.video == nil || youtube.needsJavaScriptSetting)
        }
    }
}

struct TodayQuadrant: View {
    @Bindable var today: TodayModel
    let timer: PomodoroTimer

    static let tint = Palette.accent

    var body: some View {
        // timer.now ticks while the timer runs, so the time below counts up live.
        let now = timer.isRunning ? timer.now : Date()
        return VStack(alignment: .trailing, spacing: 3) {
            Text("NOW")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Self.tint)
            TextField("What's your focus?", text: $today.intention)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.trailing)
                .onSubmit { NSApp.keyWindow?.makeFirstResponder(nil) }
            HStack(spacing: 6) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(FocusStats.durationText(today.focusToday(now: now))) / \(today.dailyGoalHours)h")
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Color.primary)
                    Text(today.streak == 1 ? "1-day streak" : "\(today.streak)-day streak")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.6))
                }
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.12), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: today.goalProgress(now: now))
                        .stroke(Self.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 26, height: 26)
            }
            .padding(.top, 2)
        }
    }
}

struct BreaksQuadrant: View {
    let breaks: BreakIdeas
    let timer: PomodoroTimer

    static let tint = Palette.accent

    private var caption: String {
        if timer.phase.isBreak {
            return timer.isActive ? "BREAK · \(timer.remainingText)" : "BREAK"
        }
        return timer.isActive ? "BREAK IN \(timer.remainingText)" : "BREAK IDEAS"
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: breaks.current.symbol)
                    .font(.system(size: 9, weight: .bold))
                Text(caption)
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(Self.tint)
            Text(breaks.current.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(breaks.current.detail)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.6))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 2)
            HStack(spacing: 5) {
                IconButton(symbol: "shuffle") { breaks.shuffle() }
                if timer.phase.isBreak {
                    IconButton(symbol: "forward.end.fill", label: " End") { timer.skip() }
                }
            }
        }
    }
}

struct IconButton: View {
    let symbol: String
    var label: String? = nil
    var prominent = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: symbol).font(.system(size: 8, weight: .bold))
                if let label { Text(label).font(.system(size: 9, weight: .bold)) }
            }
            .foregroundStyle(Color.primary)
            .frame(minWidth: 20, minHeight: 20)
            .padding(.horizontal, label == nil ? 0 : 2)
            .background(Capsule().fill(Color.primary.opacity(prominent ? 0.22 : 0.1)))
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
