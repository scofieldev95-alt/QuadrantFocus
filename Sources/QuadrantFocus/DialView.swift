import SwiftUI

// MARK: - Shapes

/// A pie slice centred on the bottom-left direction (135°), used as the reveal mask.
/// sweep 90 = the visible quarter, 360 = the whole disk; radius shrinks for the dot.
struct RevealShape: Shape {
    var sweep: Double
    var radius: CGFloat

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(sweep, radius) }
        set { sweep = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        if sweep >= 359.5 {
            return Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        }
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: radius,
                 startAngle: .degrees(135 - sweep / 2), endAngle: .degrees(135 + sweep / 2),
                 clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// The bottom-left quarter of the disk (before rotation).
struct QuarterWedge: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: rect.width / 2, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct ArcShape: Shape {
    var start: Double
    var sweep: Double
    var radius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, CGFloat> {
        get { AnimatablePair(AnimatablePair(start, sweep), radius) }
        set { start = newValue.first.first; sweep = newValue.first.second; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        guard sweep > 0.5 else { return Path() }
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius,
                 startAngle: .degrees(start), endAngle: .degrees(start + sweep), clockwise: false)
        return p
    }
}

// MARK: - Dial

struct DialView: View {
    let timer: PomodoroTimer
    let music: MusicPlayer
    let youtube: YouTubeMonitor
    let today: TodayModel
    let breaks: BreakIdeas
    @Bindable var dial: DialModel
    let actions: DialActions

    private let R = DialMetrics.radius
    private let springy = Animation.spring(response: 0.38, dampingFraction: 0.82)

    private var mode: DialModel.Mode { dial.mode(active: timer.isActive || music.isPlaying || youtube.isPlaying) }

    var body: some View {
        ZStack {
            disk
            progressRing
            hub
        }
        .frame(width: 2 * R, height: 2 * R)
        .coordinateSpace(name: "dial")
        .mask(revealMask)
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .frame(width: DialMetrics.side, height: DialMetrics.side)
        .environment(\.colorScheme, timer.phase.isBreak ? .light : .dark)  // white dial during breaks
        .animation(springy, value: mode)
    }

    private var revealMask: some View {
        switch mode {
        case .dot: RevealShape(sweep: 360, radius: DialMetrics.dotRadius)
        case .quarter: RevealShape(sweep: 90, radius: R)
        case .full: RevealShape(sweep: 360, radius: R)
        }
    }

    // MARK: Disk

    private var disk: some View {
        ZStack {
            Circle().fill(Palette.background.opacity(timer.phase.isBreak ? max(dial.backgroundOpacity, 0.93) : dial.backgroundOpacity))  // keep the break dial clearly white
            ForEach(Quadrant.allCases) { quadrant in
                quadrantLayer(quadrant)
            }
            Path { p in
                p.move(to: CGPoint(x: R, y: 0)); p.addLine(to: CGPoint(x: R, y: 2 * R))
                p.move(to: CGPoint(x: 0, y: R)); p.addLine(to: CGPoint(x: 2 * R, y: R))
            }
            .stroke(Palette.divider, lineWidth: 1)
            .opacity(mode == .dot ? 0 : 1)
            .allowsHitTesting(false)
        }
        .frame(width: 2 * R, height: 2 * R)
        .rotationEffect(.degrees(dial.diskAngle))
        .gesture(rimDrag)
    }

    private func quadrantLayer(_ quadrant: Quadrant) -> some View {
        let isSelected = quadrant == dial.selected
        return ZStack {
            QuarterWedge()
                .fill(isSelected ? Palette.selection : Color.clear)
                .contentShape(QuarterWedge())
                .onTapGesture { if !isSelected { dial.select(quadrant) } }

            if isSelected {
                // Content box hugs the centre so it fits inside the quarter.
                QuadrantContent(quadrant: quadrant, timer: timer, music: music, youtube: youtube, today: today, breaks: breaks)
                    .frame(width: 96, height: 80, alignment: .topTrailing)
                    .position(x: R - 14 - 48, y: R + 14 + 40)
                    .opacity(mode == .dot ? 0 : 1)
            } else {
                VStack(spacing: 3) {
                    Image(systemName: quadrant.symbol).font(.system(size: 17, weight: .medium))
                    Text(quadrant.title).font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(Color.primary.opacity(0.55))
                .rotationEffect(.degrees(-(Double(quadrant.rawValue) * 90 + dial.diskAngle)))
                .position(x: R * 0.58, y: R * 1.42)
                .allowsHitTesting(false)
            }
        }
        .frame(width: 2 * R, height: 2 * R)
        .rotationEffect(.degrees(Double(quadrant.rawValue) * 90))
    }

    private var rimDrag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("dial"))
            .onChanged { value in
                let center = CGPoint(x: R, y: R)
                let angle = Self.angle(of: value.location, around: center)
                if dial.lastDragAngle == nil {
                    dial.lastDragAngle = Self.angle(of: value.startLocation, around: center)
                    dial.isInteracting = true
                }
                var delta = angle - (dial.lastDragAngle ?? angle)
                if delta > 180 { delta -= 360 }
                if delta < -180 { delta += 360 }
                dial.dragOffset += delta
                dial.lastDragAngle = angle
            }
            .onEnded { _ in
                dial.lastDragAngle = nil
                dial.isInteracting = false
                dial.commitDrag()
            }
    }

    private static func angle(of point: CGPoint, around center: CGPoint) -> Double {
        atan2(point.y - center.y, point.x - center.x) * 180 / .pi
    }

    // MARK: Progress ring

    private var progressRing: some View {
        let geometry: (start: Double, full: Double, radius: CGFloat) = switch mode {
        case .dot: (-90, 360, DialMetrics.dotRadius - 3)
        case .quarter: (90, 90, R - 3)
        case .full: (90, 90, R - 3)
        }
        return ZStack {
            ArcShape(start: geometry.start, sweep: geometry.full, radius: geometry.radius)
                .stroke(Palette.track, lineWidth: 3)
            ArcShape(start: geometry.start, sweep: geometry.full * timer.progress, radius: geometry.radius)
                .stroke(timer.phase.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .frame(width: 2 * R, height: 2 * R)
        .allowsHitTesting(false)
    }

    // MARK: Hub (tap = start/pause, drag = move the dial)

    private var hub: some View {
        Circle()
            .fill(timer.phase.tint.opacity(timer.isActive ? 0.95 : 0.55))
            .frame(width: DialMetrics.hubRadius * 2, height: DialMetrics.hubRadius * 2)
            .overlay {
                Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.onAccent)
                    .opacity(mode == .full ? 1 : 0)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        if dial.isMovingWindow {
                            actions.continueMove()
                        } else if hypot(value.translation.width, value.translation.height) > 3 {
                            dial.isMovingWindow = true
                            actions.beginMove()
                        }
                    }
                    .onEnded { _ in
                        if dial.isMovingWindow {
                            actions.endMove()
                        } else {
                            timer.toggle()
                        }
                        dial.isMovingWindow = false
                    }
            )
    }
}
