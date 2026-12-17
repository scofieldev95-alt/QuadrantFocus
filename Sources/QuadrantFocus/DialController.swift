import AppKit
import QuartzCore
import Observation
import SwiftUI

enum DialMetrics {
    static let radius: CGFloat = 150
    static let margin: CGFloat = 16   // room for the shadow
    static let hubRadius: CGFloat = 18
    static let dotRadius: CGFloat = 16
    static var side: CGFloat { 2 * (radius + margin) }
}

/// Borderless floating panel that never activates the app or steals focus.
final class DialPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Let the dial be tucked partly off-screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

struct DialActions {
    var beginMove: () -> Void
    var continueMove: () -> Void
    var endMove: () -> Void
}

/// Owns the panel: hover detection, click-through outside the visible shape,
/// scroll/trackpad rotation, and moving/saving the position.
@MainActor
@Observable
final class DialController {
    private(set) var isShown = false

    @ObservationIgnored private let timer: PomodoroTimer
    @ObservationIgnored private let dial: DialModel
    @ObservationIgnored private let music: MusicPlayer
    @ObservationIgnored private let youtube: YouTubeMonitor
    @ObservationIgnored private let today: TodayModel
    @ObservationIgnored private let breaks: BreakIdeas
    @ObservationIgnored private var panel: DialPanel?
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var eventMonitor: Any?
    @ObservationIgnored private var leaveSince: Date?
    @ObservationIgnored private var home = NSPoint.zero
    @ObservationIgnored private var moveStartMouse = NSPoint.zero
    @ObservationIgnored private var moveStartOrigin = NSPoint.zero
    @ObservationIgnored private var scrollAccum: CGFloat = 0
    @ObservationIgnored private var scrollCooldownUntil = Date.distantPast

    init(timer: PomodoroTimer, dial: DialModel, music: MusicPlayer, youtube: YouTubeMonitor,
         today: TodayModel, breaks: BreakIdeas) {
        self.youtube = youtube
        self.today = today
        self.breaks = breaks
        self.timer = timer
        self.dial = dial
        self.music = music
    }

    func show() {
        if panel == nil { buildPanel() }
        panel?.orderFrontRegardless()
        isShown = true
        startPolling()
    }

    func hide() {
        panel?.orderOut(nil)
        isShown = false
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func moveToDefaultPosition() {
        home = defaultHome()
        saveHome()
        updatePlacement()
    }

    // MARK: Setup

    private func buildPanel() {
        let side = DialMetrics.side
        let panel = DialPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side))
        let actions = DialActions(
            beginMove: { [weak self] in self?.beginMove() },
            continueMove: { [weak self] in self?.continueMove() },
            endMove: { [weak self] in self?.endMove() }
        )
        let host = NSHostingView(rootView: DialView(timer: timer, music: music, youtube: youtube, today: today, breaks: breaks, dial: dial, actions: actions))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: side, height: side)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        self.panel = panel

        home = savedHome() ?? defaultHome()
        place(center: home, animated: false)

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .rotate]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                return self.handle(event)
            }
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    // MARK: Hover + click-through

    /// Where the dial rests (its centre). Docked = the top-right corner of the screen.
    private var panelCenter: NSPoint {
        guard let panel else { return home }
        return NSPoint(x: panel.frame.midX, y: panel.frame.midY)
    }

    private func poll() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        let radius = DialMetrics.radius
        func distance(to point: NSPoint) -> CGFloat { hypot(mouse.x - point.x, mouse.y - point.y) }

        // The resting shapes are measured from `home`. The visible slot is the
        // bottom-left quarter (AppKit's y axis points up).
        let dx = mouse.x - home.x
        let dy = mouse.y - home.y
        let inDot = distance(to: home) <= DialMetrics.dotRadius + 3
        let inQuarter = (distance(to: home) <= radius && dx <= 0 && dy <= 0)
            || distance(to: home) <= DialMetrics.hubRadius
        // While open, the circle may have slid away from the corner: count both
        // where it is now and where it is heading, plus the docked quarter.
        let inOpenCircle = distance(to: panelCenter) <= radius + 2
            || distance(to: expandedCenter(for: home)) <= radius + 2

        let inVisible: Bool
        switch dial.mode(active: timer.isActive || music.isPlaying || youtube.isPlaying) {
        case .dot: inVisible = inDot
        case .quarter: inVisible = inQuarter
        case .full: inVisible = inOpenCircle
        }

        if dial.isHovering {
            if inOpenCircle || inQuarter || dial.isInteracting {
                leaveSince = nil
            } else if let since = leaveSince {
                if Date().timeIntervalSince(since) > 0.35 {
                    dial.isHovering = false
                    leaveSince = nil
                    updatePlacement()
                }
            } else {
                leaveSince = Date()
            }
        } else if inVisible {
            dial.isHovering = true
            updatePlacement()
        }

        let acceptsMouse = dial.isInteracting
            || (dial.isHovering ? distance(to: panelCenter) <= radius + 2 : inVisible)
        if panel.ignoresMouseEvents == acceptsMouse {
            panel.ignoresMouseEvents = !acceptsMouse
        }
    }

    /// Open = slide so the whole circle is on screen; closed = back to `home`.
    private func updatePlacement() {
        let target = dial.isHovering ? expandedCenter(for: home) : home
        if hypot(target.x - panelCenter.x, target.y - panelCenter.y) > 0.5 {
            place(center: target, animated: true)
        }
    }

    /// `home` nudged inwards just enough for the full circle to fit on its screen.
    private func expandedCenter(for point: NSPoint) -> NSPoint {
        guard let frame = screen(containing: point)?.visibleFrame else { return point }
        let pad = DialMetrics.radius + 6
        return NSPoint(
            x: min(max(point.x, frame.minX + pad), frame.maxX - pad),
            y: min(max(point.y, frame.minY + pad), frame.maxY - pad)
        )
    }

    // MARK: Scroll wheel + trackpad rotate

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel else { return event }
        switch event.type {
        case .scrollWheel:
            // Ignore momentum so one flick moves one quarter.
            if !event.momentumPhase.isEmpty { return nil }
            if event.phase == .began { scrollAccum = 0 }
            let raw = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
                ? event.scrollingDeltaY : event.scrollingDeltaX
            scrollAccum += event.hasPreciseScrollingDeltas ? raw : raw * 12
            if abs(scrollAccum) >= 36, Date() >= scrollCooldownUntil {
                dial.rotate(by: scrollAccum > 0 ? -1 : 1)
                scrollAccum = 0
                scrollCooldownUntil = Date().addingTimeInterval(0.3)
            }
            return nil
        case .rotate:
            dial.isInteracting = true
            // AppKit reports counter-clockwise as positive; the dial uses clockwise.
            dial.dragOffset -= Double(event.rotation)
            if event.phase == .ended || event.phase == .cancelled {
                dial.isInteracting = false
                dial.commitDrag()
            }
            return nil
        default:
            return event
        }
    }

    // MARK: Moving

    private func beginMove() {
        guard let panel else { return }
        dial.isInteracting = true
        moveStartMouse = NSEvent.mouseLocation
        moveStartOrigin = panel.frame.origin
    }

    private func continueMove() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        panel.setFrameOrigin(NSPoint(
            x: moveStartOrigin.x + mouse.x - moveStartMouse.x,
            y: moveStartOrigin.y + mouse.y - moveStartMouse.y
        ))
    }

    private func endMove() {
        dial.isInteracting = false
        home = snappedToCorner(panelCenter)
        saveHome()
        updatePlacement()
    }

    private func place(center: NSPoint, animated: Bool) {
        guard let panel else { return }
        let side = DialMetrics.side
        let frame = NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.insetBy(dx: -2, dy: -2).contains(point) } ?? NSScreen.main
    }

    private func topRightCorner(of screen: NSScreen?) -> NSPoint {
        let frame = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: frame.maxX, y: frame.maxY)
    }

    /// Dropping the dial near the top-right corner docks it there.
    private func snappedToCorner(_ point: NSPoint) -> NSPoint {
        let corner = topRightCorner(of: screen(containing: point))
        return hypot(point.x - corner.x, point.y - corner.y) < 130 ? corner : point
    }

    private func defaultHome() -> NSPoint {
        topRightCorner(of: NSScreen.main)
    }

    private func savedHome() -> NSPoint? {
        let d = UserDefaults.standard
        guard d.object(forKey: "dialHomeX") != nil else { return nil }
        let point = NSPoint(x: d.double(forKey: "dialHomeX"), y: d.double(forKey: "dialHomeY"))
        return NSScreen.screens.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(point) } ? point : nil
    }

    private func saveHome() {
        UserDefaults.standard.set(Double(home.x), forKey: "dialHomeX")
        UserDefaults.standard.set(Double(home.y), forKey: "dialHomeY")
    }
}
