import SwiftUI

// Where the first screen's mark sits, for the splash to land on.
struct MarkSpot: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension EnvironmentValues {
    // While the splash flies, the first screen's own mark waits under it.
    @Entry var splashing = false
}

#if os(iOS)
    // The launch's mark: it draws itself in the middle of the screen, then flies
    // to the first screen's mark, or fades where it is when there's none. The
    // screen under it works from the first frame.
    struct Splash: View {
        let target: CGRect?
        let done: () -> Void
        @State private var landed = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            GeometryReader { proxy in
                let middle = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                let landing = reduceMotion ? nil : target
                ZStack {
                    Look.canvas
                        .opacity(landed ? 0 : 1)
                    Mark(size: Look.Size.splashMark, draws: true)
                        .environment(\.splashing, false)
                        .scaleEffect(landed ? (landing?.width ?? Look.Size.splashMark) / Look.Size.splashMark : 1)
                        .position(landed ? (landing.map { CGPoint(x: $0.midX, y: $0.midY) } ?? middle) : middle)
                        .opacity(landed && landing == nil ? 0 : 1)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .task { await land() }
        }

        // The flight starts as soon as the screen under it is up; the waves keep drawing as it flies.
        private func land() async {
            await Task.yield()
            let flight: Animation =
                reduceMotion || target == nil
                ? .easeOut(duration: Look.Motion.swap)
                : .timingCurve(Look.Curve.markDraw, duration: Look.Motion.move)
            withAnimation(flight) {
                landed = true
            }
            try? await Task.sleep(for: .seconds(Look.Motion.splash))
            done()
        }
    }
#endif
