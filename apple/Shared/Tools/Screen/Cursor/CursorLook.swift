#if os(macOS)
    import SwiftUI

    // CursorLook holds the cursor's sizes in points and times in seconds, the same
    // on every platform until shared/look/tokens.json holds them.
    enum CursorLook {
        // The colours ignore light and dark, as the cursor sits over other apps.
        static let accent = Color(red: 0x5B / 255, green: 0x8C / 255, blue: 0xFF / 255)
        static let rim = Color.white
        static let chip = Color(red: 0x1E / 255, green: 0x1F / 255, blue: 0x23 / 255).opacity(0.92)
        static let chipText = Color(red: 0xE8 / 255, green: 0xE9 / 255, blue: 0xED / 255)

        static let dotRadius = 8.0
        static let rimWidth = 2.0
        static let haloRadius = 20.0
        static let haloOpacity = 0.35
        static let rippleRadius = 32.0
        static let rippleWidth = 3.0
        static let trailWidth = 4.0
        static let trailOpacity = 0.6
        static let pinchDotRadius = 6.0
        static let pinchNear = 12.0
        static let pinchFar = 48.0
        static let chevronWidth = 12.0
        static let chevronHeight = 6.0
        static let chevronStroke = 3.0
        static let chevronGap = 8.0
        static let arrowStart = 20.0
        static let scrollTravel = 16.0
        static let chipHeight = 24.0
        static let chipPadding = 8.0
        static let chipRadius = 8.0
        static let chipTextSize = 13.0
        static let chipOffset = 12.0
        static let caretWidth = 2.0
        static let caretHeight = 14.0
        static let frameWidth = 3.0
        static let frameOpacity = 0.8
        static let frameGlow = 24.0
        static let frameGlowOpacity = 0.3

        // A glide takes 250 ms plus 0.25 ms a point, at most 400 ms.
        static let shortestGlide = 0.25
        static let longestGlide = 0.4
        static let glidePerPoint = 0.00025
        static let appear = 0.15
        static let ripple = 0.4
        static let trailFade = 0.25
        static let zoom = 0.4
        static let scroll = 0.4
        static let chipFade = 0.15
        static let chipStay = 0.8
        static let caretBlink = 0.4
        static let idle = 1.0
        static let fade = 0.38

        // ease is xenon's motion curve, cubic-bezier(0.2, 0, 0, 1).
        static func ease(_ seconds: Double) -> Animation {
            .timingCurve(0.2, 0, 0, 1, duration: seconds)
        }
    }
#endif
