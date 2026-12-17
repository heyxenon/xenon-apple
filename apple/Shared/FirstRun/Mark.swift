import SwiftUI

// xenon's mark from shared/assets/logo/mark.svg; the first one that draws
// itself in a launch plays the intro, unless Reduce Motion is on.
struct Mark: View {
    let size: CGFloat
    private let draws: Bool  // the first screen's mark, which the splash lands on
    @State private var drawn: CGFloat  // how much of each wave shows, 0 to 1
    @State private var glow = 0.0
    @State private var spread: CGFloat = 0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.splashing) private var splashing

    // Only the first screen of a launch draws its mark, as a splash would.
    @MainActor private static var played = false

    init(size: CGFloat, draws: Bool = false) {
        self.size = size
        self.draws = draws
        _drawn = State(initialValue: draws && !Mark.played ? 0 : 1)
    }

    var body: some View {
        // mark.svg draws in a 240-point box with 18-point strokes.
        let scale = size / 240
        let stroke = StrokeStyle(lineWidth: 18 * scale, lineCap: .round)
        ZStack {
            Circle()
                .fill(Look.markGlow)
                .frame(width: 36 * scale, height: 36 * scale)
                .blur(radius: 6 * scale)
                .scaleEffect(spread)
                .opacity(glow)
            Wave(rising: true).trim(from: 0, to: drawn).stroke(Look.markBlue, style: stroke)
            Wave(rising: false).trim(from: 1 - drawn, to: 1).stroke(Look.markInk, style: stroke)
        }
        .frame(width: size, height: size)
        .opacity(draws && splashing ? 0 : 1)
        .anchorPreference(key: MarkSpot.self, value: .bounds) { draws ? $0 : nil }
        .accessibilityHidden(true)
        .task { await playIntro() }
    }

    // The waves draw in from opposite ends while a glow flashes where they cross.
    private func playIntro() async {
        guard drawn < 1 else { return }
        Mark.played = true
        if reduceMotion {
            drawn = 1
            return
        }
        withAnimation(.timingCurve(Look.Curve.markDraw, duration: Look.Motion.markDraw)) {
            drawn = 1
        }
        try? await Task.sleep(for: .seconds(Look.Motion.markFlash))
        withAnimation(.timingCurve(Look.Curve.markRise, duration: Look.Motion.markRise)) {
            glow = 1
            spread = 1.1
        }
        try? await Task.sleep(for: .seconds(Look.Motion.markRise))
        withAnimation(.timingCurve(Look.Curve.markFade, duration: Look.Motion.markFade)) {
            glow = 0
            spread = 1.6
        }
    }
}

// One of the mark's two strokes; the rising one goes up first.
private struct Wave: Shape {
    let rising: Bool

    func path(in rect: CGRect) -> Path {
        let peak: CGFloat = rising ? 20 : 220
        let trough: CGFloat = rising ? 220 : 20
        var path = Path()
        path.move(to: CGPoint(x: 24, y: 120))
        path.addLine(to: CGPoint(x: 38, y: 120))
        path.addCurve(to: CGPoint(x: 120, y: 120), control1: CGPoint(x: 78, y: 120), control2: CGPoint(x: 84, y: peak))
        path.addCurve(to: CGPoint(x: 202, y: 120), control1: CGPoint(x: 156, y: trough), control2: CGPoint(x: 162, y: 120))
        path.addLine(to: CGPoint(x: 216, y: 120))
        let scale = min(rect.width, rect.height) / 240
        return path.applying(CGAffineTransform(scaleX: scale, y: scale))
    }
}
