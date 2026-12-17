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
    // "Golden Twilight" palette, same as Sources/QuadrantFocus/Palette.swift.
    let ink = Color(red: 0x00/255, green: 0x08/255, blue: 0x14/255)
    let midnight = Color(red: 0x00/255, green: 0x1D/255, blue: 0x3D/255)
    let blue = Color(red: 0x00/255, green: 0x35/255, blue: 0x66/255)
    let gold = Color(red: 0xFF/255, green: 0xC3/255, blue: 0x00/255)
    let yellow = Color(red: 0xFF/255, green: 0xD6/255, blue: 0x0A/255)

    var body: some View {
        ZStack {
            // macOS icon tile: 824pt rounded square centred on a 1024 canvas.
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [midnight, ink], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)

            ZStack {
                Circle().fill(ink)
                Wedge(start: 180).fill(blue)   // top-left: music
                Wedge(start: 270).fill(blue.opacity(0.45))      // top-right: now
                Wedge(start: 0).fill(gold.opacity(0.3))       // bottom-right: breaks
                Wedge(start: 90).fill(                          // bottom-left: timer, lit
                    LinearGradient(colors: [gold, yellow],
                                   startPoint: .bottomLeading, endPoint: .center)
                )
                Path { p in
                    p.move(to: CGPoint(x: 300, y: 0)); p.addLine(to: CGPoint(x: 300, y: 600))
                    p.move(to: CGPoint(x: 0, y: 300)); p.addLine(to: CGPoint(x: 600, y: 300))
                }
                .stroke(ink, lineWidth: 14)
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 6)
                Circle()
                    .fill(Color.white)
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                Circle().fill(ink).frame(width: 52, height: 52)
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
