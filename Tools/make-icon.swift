// Draws QuadrantFocus's app icon and writes Resources/AppIcon.icns.
// Run from the project folder:  swiftc -o /tmp/make-icon Tools/make-icon.swift && /tmp/make-icon
import AppKit
import SwiftUI

struct Wedge: Shape {
    let start: Double
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: rect.width / 2, startAngle: .degrees(start), endAngle: .degrees(start + 90), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct Icon: View {
    let coral = Color(red: 0.96, green: 0.42, blue: 0.32)
    let violet = Color(red: 0.62, green: 0.56, blue: 1.0)
    let sky = Color(red: 0.36, green: 0.78, blue: 0.95)
    let mint = Color(red: 0.32, green: 0.78, blue: 0.58)

    var body: some View {
        ZStack {
            // macOS icon tile: 824pt rounded square centred on a 1024 canvas.
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.09)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)

            ZStack {
                Circle().fill(Color(white: 0.06))
                Wedge(start: 180).fill(violet.opacity(0.22))   // top-left: music
                Wedge(start: 270).fill(sky.opacity(0.22))      // top-right: now
                Wedge(start: 0).fill(mint.opacity(0.22))       // bottom-right: breaks
                Wedge(start: 90).fill(                          // bottom-left: timer, lit
                    LinearGradient(colors: [coral, Color(red: 1.0, green: 0.58, blue: 0.4)],
                                   startPoint: .bottomLeading, endPoint: .center)
                )
                Path { p in
                    p.move(to: CGPoint(x: 300, y: 0)); p.addLine(to: CGPoint(x: 300, y: 600))
                    p.move(to: CGPoint(x: 0, y: 300)); p.addLine(to: CGPoint(x: 600, y: 300))
                }
                .stroke(Color(white: 0.06), lineWidth: 14)
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 6)
                Circle()
                    .fill(Color.white)
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                Circle().fill(coral).frame(width: 52, height: 52)
            }
            .frame(width: 600, height: 600)
        }
        .frame(width: 1024, height: 1024)
    }
}

MainActor.assumeIsolated {
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = 1
    guard let image = renderer.cgImage else { fatalError("render failed") }
    let fm = FileManager.default
    let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
    try? fm.removeItem(at: iconset)
    try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

    func write(_ size: Int, _ name: String) {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        ctx.imageInterpolation = .high
        NSGraphicsContext.current = ctx
        NSImage(cgImage: image, size: NSSize(width: 1024, height: 1024))
            .draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        try! bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
    for base in [16, 32, 128, 256, 512] {
        write(base, "icon_\(base)x\(base).png")
        write(base * 2, "icon_\(base)x\(base)@2x.png")
    }
    // Keep a full-size preview next to the icns.
    let preview = URL(fileURLWithPath: "Resources/AppIcon-preview.png")
    try? fm.removeItem(at: preview)
    try! fm.copyItem(at: iconset.appendingPathComponent("icon_512x512@2x.png"), to: preview)

    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
    try! task.run()
    task.waitUntilExit()
    print(task.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
}
