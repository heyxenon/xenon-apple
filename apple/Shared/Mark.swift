import SwiftUI

// xenon's mark from shared/assets/logo/mark.svg, which can draw itself in
// unless Reduce Motion is on.
struct Mark: View {
    let size: CGFloat
    @State private var drawn: CGFloat // how much of each wave shows, 0 to 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(size: CGFloat, draws: Bool = false) {
        self.size = size
        _drawn = State(initialValue: draws ? 0 : 1)
    }

    var body: some View {
        // mark.svg draws in a 240-point box with 18-point strokes.
        let stroke = StrokeStyle(lineWidth: 18 * size / 240, lineCap: .round)
        ZStack {
            Wave(rising: true).trim(from: 0, to: drawn).stroke(Color.markBlue, style: stroke)
            Wave(rising: false).trim(from: 1 - drawn, to: 1).stroke(Color.markInk, style: stroke)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear {
            guard drawn < 1 else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) {
                drawn = 1
            }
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
