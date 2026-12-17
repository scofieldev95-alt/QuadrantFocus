import AppKit
import Observation

/// Watches Google Chrome for YouTube tabs using AppleScript (Apple's official
/// automation route), and controls them by running a line of JavaScript in the
/// tab that calls YouTube's own player commands.
///
/// Needs two one-time permissions:
/// - macOS: "QuadrantFocus wants to control Google Chrome" (asked automatically).
/// - Chrome: View › Developer › Allow JavaScript from Apple Events
///   (without it we still see the title, but not play state or controls).
@MainActor
@Observable
final class YouTubeMonitor {
    enum PlayState: String {
        case playing, paused, none
        /// Chrome refused to run JavaScript, so the play state is unknown.
        case noJavaScript = "nojs"
    }

    struct VideoTab: Equatable {
        let tabID: String
        let title: String
        var state: PlayState
        var isAd = false
        var canSkipAd = false
    }

    private(set) var video: VideoTab?
    /// macOS automation permission for Chrome was refused.
    private(set) var notAuthorized = false

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "youtubeEnabled")
            if !isEnabled { video = nil }
        }
    }

    /// Click YouTube's "Skip" button as soon as it appears.
    var autoSkipAds: Bool {
        didSet { UserDefaults.standard.set(autoSkipAds, forKey: "youtubeAutoSkipAds") }
    }

    var isPlaying: Bool { video?.state == .playing }
    var needsJavaScriptSetting: Bool { video?.state == .noJavaScript }

    /// Called when a YouTube video goes from not playing to playing.
    @ObservationIgnored var onStartedPlaying: (() -> Void)?
    /// Called just before we tell YouTube to play (used to pause the app's own sound).
    @ObservationIgnored var onWillPlay: (() -> Void)?

    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var pollInFlight = false
    /// Bumped on every button press so a slower, older check can't undo it.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastAutoSkip = Date.distantPast
    /// After skipping an ad, YouTube can leave the real video paused: until this
    /// time, press play whenever we see the video (not an ad) paused.
    @ObservationIgnored private var resumeAfterSkipUntil: Date?

    private static let chromeBundleID = "com.google.Chrome"

    init() {
        let d = UserDefaults.standard
        isEnabled = d.object(forKey: "youtubeEnabled") as? Bool ?? true
        autoSkipAds = d.object(forKey: "youtubeAutoSkipAds") as? Bool ?? false
    }

    func start() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        poll()
    }

    // MARK: Controls

    func toggle() {
        resumeAfterSkipUntil = nil  // you're in control again
        guard let video else { return }
        if video.state == .playing {
            send(Self.pauseJS, optimistic: .paused)
        } else {
            onWillPlay?()
            send(Self.playJS, optimistic: .playing)
        }
    }

    func pauseIfPlaying() {
        resumeAfterSkipUntil = nil
        guard isPlaying else { return }
        send(Self.pauseJS, optimistic: .paused)
    }

    func next() { send(Self.nextJS, optimistic: nil) }
    func restart() { send(Self.restartJS, optimistic: nil) }
    func skipAd() {
        resumeAfterSkipUntil = Date().addingTimeInterval(8)
        send(Self.skipAdJS, optimistic: nil)
    }

    // MARK: Polling

    private var chromeIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.chromeBundleID).isEmpty
    }

    private func poll() {
        // Never launch Chrome ourselves: only ask when it's already open.
        guard isEnabled, chromeIsRunning else {
            video = nil
            return
        }
        guard !pollInFlight else { return }
        pollInFlight = true
        let startedAt = generation
        Task.detached {
            let result = Self.runOSAScript(Self.listScript, arguments: [])
            await MainActor.run { self.handlePoll(result, startedAt: startedAt) }
        }
    }

    private func handlePoll(_ result: ScriptResult, startedAt: Int) {
        pollInFlight = false
        guard startedAt == generation else { return } // a button was pressed meanwhile
        notAuthorized = result.error?.contains("-1743") ?? false
        guard result.error == nil else {
            video = nil
            return
        }
        let tabs: [VideoTab] = result.output
            .split(separator: "\n")
            .compactMap { line in
                let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard parts.count == 3 else { return nil }
                var tab = VideoTab(tabID: String(parts[0]), title: Self.cleanTitle(String(parts[2])), state: .none)
                Self.apply(stateString: String(parts[1]), to: &tab)
                return tab
            }
        // Prefer a playing tab, then the tab we were already showing, then any paused video.
        let chosen = tabs.first { $0.state == .playing }
            ?? tabs.first { $0.tabID == video?.tabID }
            ?? tabs.first { $0.state == .paused }
            ?? tabs.first { $0.state == .noJavaScript }
        update(to: chosen)
        resumeIfNeededAfterSkip()

        if autoSkipAds, chosen?.canSkipAd == true, Date().timeIntervalSince(lastAutoSkip) > 2 {
            lastAutoSkip = Date()
            skipAd()
        }
    }

    private func resumeIfNeededAfterSkip() {
        guard let until = resumeAfterSkipUntil else { return }
        guard Date() < until, let video else {
            resumeAfterSkipUntil = nil
            return
        }
        if video.isAd { return }                    // still an ad (or the next one in a row)
        if video.state == .playing {
            resumeAfterSkipUntil = nil              // the real video is playing: done
        } else if video.state == .paused {
            send(Self.playJS, optimistic: nil)      // same command as the play button
        }
    }

    private func update(to newVideo: VideoTab?) {
        let wasPlaying = isPlaying
        if newVideo != video { video = newVideo }
        if !wasPlaying && isPlaying { onStartedPlaying?() }
    }

    /// Runs one command in the tab. The script answers with the tab's new state,
    /// so the dial updates as soon as Chrome replies, not at the next check.
    private func send(_ javaScript: String, optimistic: PlayState?) {
        guard var current = video, chromeIsRunning, current.state != .noJavaScript else { return }
        generation += 1
        let sentAt = generation
        if let optimistic {
            current.state = optimistic
            update(to: current)
        }
        let tabID = current.tabID
        Task.detached {
            let result = Self.runOSAScript(Self.controlScript, arguments: [tabID, javaScript])
            await MainActor.run { self.handleControl(result, tabID: tabID, sentAt: sentAt) }
        }
    }

    private func handleControl(_ result: ScriptResult, tabID: String, sentAt: Int) {
        guard sentAt == generation, var current = video, current.tabID == tabID else { return }
        let answer = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.error == nil, answer != "missing", !answer.isEmpty {
            Self.apply(stateString: answer, to: &current)
            update(to: current)
            if current.state == .playing && !current.isAd { resumeAfterSkipUntil = nil }
        }
        // Check again shortly: "next video" and ad skips take a moment to load.
        generation += 1
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            self.poll()
        }
    }

    /// Parses "playing|ad|skip", e.g. "playing|1|0", or "none" / "nojs".
    nonisolated private static func apply(stateString: String, to tab: inout VideoTab) {
        let fields = stateString.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "|")
        tab.state = PlayState(rawValue: fields.first.map(String.init) ?? "") ?? .none
        tab.isAd = fields.count > 1 && fields[1] == "1"
        tab.canSkipAd = fields.count > 2 && fields[2] == "1"
    }

    // MARK: Scripts

    /// Shared JavaScript prelude: finds the player and its <video>.
    nonisolated private static let findPlayer =
        "const p=document.querySelector('#movie_player');const v=(p&&p.querySelector('video'))||document.querySelector('video');"

    /// JavaScript that reports "state|ad|skippable".
    nonisolated private static let reportState =
        "if(!v)return 'none';"
        + "const ad=p&&p.classList.contains('ad-showing')?1:0;"
        + "const s=document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button,.ytp-ad-skip-button-modern');"
        + "const sk=s&&s.offsetParent!==null?1:0;"
        + "return (v.paused?'paused':'playing')+'|'+ad+'|'+sk;"

    nonisolated private static func script(_ action: String) -> String {
        "(()=>{" + findPlayer + action + reportState + "})()"
    }

    nonisolated private static let stateJS = script("")
    nonisolated private static let playJS = script("if(p&&p.playVideo){p.playVideo()}else if(v){v.play()}")
    nonisolated private static let pauseJS = script("if(p&&p.pauseVideo){p.pauseVideo()}else if(v){v.pause()}")
    nonisolated private static let restartJS = script("if(p&&p.seekTo){p.seekTo(0,true)}else if(v){v.currentTime=0}")
    nonisolated private static let nextJS = script(
        "const n=document.querySelector('.ytp-next-button,ytmusic-player-bar .next-button');"
        + "if(n){n.click()}else if(p&&p.nextVideo){p.nextVideo()}"
    )
    /// YouTube ignores scripted clicks on its Skip button, so once that button is
    /// showing we jump the ad to its end instead, which lands in the same place.
    /// Only runs while YouTube offers the skip; unskippable ads are left alone.
    nonisolated private static let skipAdJS = script(
        "const b=document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button,.ytp-ad-skip-button-modern');"
        + "const skippable=b&&b.offsetParent!==null&&p&&p.classList.contains('ad-showing');"
        + "if(skippable&&v&&isFinite(v.duration)&&v.duration>0){v.currentTime=v.duration}"
    )

    /// Lists YouTube video tabs as "tabID<TAB>state<TAB>title" lines.
    nonisolated private static let listScript = """
        on run argv
            set sep to character id 9
            set js to "\(stateJS.replacingOccurrences(of: "\"", with: "\\\""))"
            set out to ""
            tell application id "com.google.Chrome"
                repeat with w in windows
                    repeat with t in tabs of w
                        set pageURL to URL of t
                        if pageURL contains "youtube.com/watch" or pageURL contains "youtube.com/live" or pageURL contains "youtube.com/shorts" or pageURL contains "music.youtube.com" then
                            set playState to "nojs"
                            try
                                set playState to (execute t javascript js) as text
                            end try
                            set out to out & ((id of t) as text) & sep & playState & sep & (title of t) & linefeed
                        end if
                    end repeat
                end repeat
            end tell
            return out
        end run
        """

    /// Runs JavaScript (argv 2) in the tab whose id is argv 1, and returns its result.
    /// Ids are compared as text: Chrome's tab ids can be too big for AppleScript integers.
    nonisolated private static let controlScript = """
        on run argv
            set wantedID to item 1 of argv
            set js to item 2 of argv
            tell application id "com.google.Chrome"
                repeat with w in windows
                    repeat with t in tabs of w
                        if ((id of t) as text) is wantedID then
                            return (execute t javascript js) as text
                        end if
                    end repeat
                end repeat
            end tell
            return "missing"
        end run
        """

    struct ScriptResult: Sendable {
        var output: String
        var error: String?
    }

    /// Runs AppleScript through /usr/bin/osascript off the main thread, with a timeout.
    nonisolated private static func runOSAScript(_ source: String, arguments: [String]) -> ScriptResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-"] + arguments
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return ScriptResult(output: "", error: error.localizedDescription)
        }
        input.fileHandleForWriting.write(Data(source.utf8))
        try? input.fileHandleForWriting.close()

        DispatchQueue.global().asyncAfter(deadline: .now() + 6) {
            if process.isRunning { process.terminate() }
        }
        let outData = output.fileHandleForReading.readDataToEndOfFile()
        let errData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let text = String(decoding: outData, as: UTF8.self)
        let errText = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return ScriptResult(output: text, error: process.terminationStatus == 0 ? nil : (errText.isEmpty ? "failed" : errText))
    }

    /// "(3) Lofi beats to study to - YouTube" → "Lofi beats to study to"
    nonisolated private static func cleanTitle(_ raw: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.hasPrefix("("), let close = title.firstIndex(of: ")"),
           title[title.index(after: title.startIndex)..<close].allSatisfy(\.isNumber) {
            title = String(title[title.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        for suffix in [" - YouTube Music", " - YouTube"] where title.hasSuffix(suffix) {
            title = String(title.dropLast(suffix.count))
        }
        return title.isEmpty ? "YouTube" : title
    }
}
