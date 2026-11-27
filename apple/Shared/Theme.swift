import SwiftUI

// Colours, spacing and corner radii for xenon's screens; text uses the
// system's text styles so it follows Dynamic Type.

extension Color {
    // Behind a screen's content.
    static let canvas = Color(light: 0xFAFCFF, dark: 0x0E0F12)
    // Behind the message box and cards that sit on the canvas.
    static let container = Color(light: 0xEFF0F3, dark: 0x1E1F23)
    // Dark enough in both modes for white text on a button to keep a contrast
    // of 4.5:1.
    static let accent = Color(light: 0x2060E0, dark: 0x2F6FEB)
    // The person's messages, and the text on them.
    static let bubble = Color(light: 0x265BC4, dark: 0x1E3A6B)
    static let onBubble = Color(light: 0xFFFFFF, dark: 0xDCE8FF)
    // A device that is online.
    static let ok = Color(light: 0x008542, dark: 0x2AB463)
    // Something that went wrong.
    static let fail = Color(light: 0xDD2729, dark: 0xF3413C)
    // The two strokes of xenon's mark.
    static let markBlue = Color(light: 0x2060E0, dark: 0x5B8CFF)
    static let markInk = Color(light: 0x0A0A0B, dark: 0xFFFFFF)

    // A colour with one shade in light mode and another in dark mode, each
    // written as 0xRRGGBB.
    init(light: UInt32, dark: UInt32) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(Color(rgb: isDark ? dark : light))
        })
        #else
        self.init(uiColor: UIColor { traits in
            UIColor(Color(rgb: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #endif
    }

    init(rgb: UInt32) {
        let red = Double((rgb >> 16) & 0xFF) / 255
        let green = Double((rgb >> 8) & 0xFF) / 255
        let blue = Double(rgb & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}

// Space between and around things, in points.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxxl: CGFloat = 48
}

// How round corners are, in points.
enum Radius {
    static let card: CGFloat = 16
    static let bubble: CGFloat = 20
}
