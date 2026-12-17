import Observation
import SwiftUI

enum Quadrant: Int, CaseIterable, Identifiable {
    case music, timer, today, breaks

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .music: "Music"
        case .timer: "Timer"
        case .today: "Now"
        case .breaks: "Breaks"
        }
    }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .timer: "timer"
        case .today: "checklist"
        case .breaks: "figure.walk"
        }
    }
}

@MainActor
@Observable
final class DialModel {
    enum Mode { case dot, quarter, full }

    /// Unbounded step count so the dial always turns the short way.
    /// The quadrant in the visible slot is `rotationSteps mod 4`.
    var rotationSteps: Int {
        didSet { UserDefaults.standard.set(selected.rawValue, forKey: "selectedQuadrant") }
    }
    /// Live, un-snapped rotation in degrees (clockwise) while dragging or twisting.
    var dragOffset: Double = 0
    var isHovering = false
    /// True while the user is dragging, twisting or moving the dial.
    var isInteracting = false

    /// How solid the dial's dark background is (text and buttons stay solid).
    var backgroundOpacity: Double {
        didSet { UserDefaults.standard.set(backgroundOpacity, forKey: "dialBackgroundOpacity") }
    }

    // Gesture bookkeeping (kept here because SwiftUI's @State macro needs full Xcode).
    @ObservationIgnored var lastDragAngle: Double?
    @ObservationIgnored var isMovingWindow = false

    init() {
        let saved = UserDefaults.standard.object(forKey: "selectedQuadrant") as? Int
        rotationSteps = saved ?? Quadrant.timer.rawValue
        backgroundOpacity = UserDefaults.standard.object(forKey: "dialBackgroundOpacity") as? Double ?? 0.72
    }

    var selected: Quadrant {
        Quadrant(rawValue: ((rotationSteps % 4) + 4) % 4) ?? .timer
    }

    /// Angle of the whole disk; quadrant `i` sits at `i * 90` on the disk.
    var diskAngle: Double { -Double(rotationSteps) * 90 + dragOffset }

    func mode(active: Bool) -> Mode {
        if isHovering { return .full }
        return active ? .quarter : .dot
    }

    func rotate(by steps: Int) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            rotationSteps += steps
        }
    }

    func select(_ quadrant: Quadrant) {
        var delta = quadrant.rawValue - selected.rawValue
        if delta > 2 { delta -= 4 }
        if delta < -2 { delta += 4 }
        rotate(by: delta)
    }

    /// Snaps a drag or twist to the nearest quarter.
    func commitDrag() {
        let steps = Int((dragOffset / 90).rounded())
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            rotationSteps -= steps
            dragOffset = 0
        }
    }
}
