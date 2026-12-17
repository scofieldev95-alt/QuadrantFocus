import AppKit
import SwiftUI

/// The app's colours, in one place. Palette: "Golden Twilight".
/// Change a hex code here to recolour the whole dial.
/// During breaks the dial turns white (see DialView, `colorScheme`).
enum Palette {
    // The five palette colours
    static let ink = Color(hex: 0x000814)
    static let midnight = Color(hex: 0x001D3D)
    static let blue = Color(hex: 0x3D5A80)
    static let gold = Color(hex: 0xFFC300)
    static let yellow = Color(hex: 0xFFD60A)

    // What each part of the dial uses. Each has a focus look (dark dial) and a
    // break look (white dial); the dial switches between them on its own.
    static let background = adaptive(focus: midnight, onBreak: .white)
    static let selection = adaptive(focus: blue.opacity(0.6), onBreak: blue.opacity(0.12))
    static let track = adaptive(focus: blue, onBreak: blue.opacity(0.15))
    static let divider = adaptive(focus: .white.opacity(0.12), onBreak: ink.opacity(0.12))
    static let accent = adaptive(focus: yellow, onBreak: blue)
    static let onAccent = adaptive(focus: ink, onBreak: .white)  // icons drawn on the accent colour
    static let text = Color.primary                              // white on focus, near-black on break

    /// A colour that follows the dial's look: dark during focus, light during breaks.
    private static func adaptive(focus: Color, onBreak: Color) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua ? NSColor(onBreak) : NSColor(focus)
        })
    }
}

extension Color {
    /// A colour from a hex code, e.g. Color(hex: 0xFFD60A).
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
