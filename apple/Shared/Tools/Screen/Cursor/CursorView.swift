#if os(macOS)
    import SwiftUI

    // CursorScene is what the panel shows, in points from its top left.
    @MainActor
    @Observable
    final class CursorScene {
        var size = CGSize.zero
        // dot keeps its place while hidden, so the next glide starts there.
        var dot: CGPoint?
        var dotShown = false
        // A new dotID fades in a fresh dot rather than gliding the old one.
        var dotID = 0
        // framed shows the glow round the screen.
        var framed = false
        var effect: CursorEffect?
    }

    // CursorEffect is what an action shows at its place.
    struct CursorEffect: Identifiable {
        enum Kind {
            case ripple
            case trail(to: CGPoint, seconds: Double)
            case caret
            case key(String)
            case scroll(String)
            case pinch(out: Bool, seconds: Double)
        }

        let id = UUID()
        let kind: Kind
        let at: CGPoint
    }

    // CursorView is only a picture, so VoiceOver skips it.
    struct CursorView: View {
        let scene: CursorScene

        var body: some View {
            ZStack(alignment: .topLeading) {
                if scene.framed {
                    ScreenFrame()
                        .transition(.opacity)
                }
                if let effect = scene.effect {
                    EffectView(effect: effect, size: scene.size)
                        .id(effect.id)
                }
                if let dot = scene.dot {
                    Dot()
                        .position(dot)
                        .opacity(scene.dotShown ? 1 : 0)
                        .id(scene.dotID)
                        .transition(.opacity)
                }
            }
            .frame(width: scene.size.width, height: scene.size.height)
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    private struct EffectView: View {
        let effect: CursorEffect
        let size: CGSize

        var body: some View {
            switch effect.kind {
            case .ripple:
                Ripple()
                    .position(effect.at)
            case .trail(let end, let seconds):
                Trail(start: effect.at, end: end, seconds: seconds)
            case .caret:
                Chip(at: effect.at, size: size) {
                    Caret()
                }
            case .key(let name):
                Chip(at: effect.at, size: size) {
                    Text(name)
                }
            case .scroll(let direction):
                ScrollArrows(direction: direction)
                    .position(effect.at)
            case .pinch(let out, let seconds):
                PinchDots(out: out, seconds: seconds)
                    .position(effect.at)
            }
        }
    }

    // Dot has a rim and a halo so it can't be taken for the person's own pointer.
    private struct Dot: View {
        var body: some View {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [CursorLook.accent.opacity(CursorLook.haloOpacity), CursorLook.accent.opacity(0)],
                            center: .center,
                            startRadius: 0,
                            endRadius: CursorLook.haloRadius
                        )
                    )
                    .frame(width: CursorLook.haloRadius * 2, height: CursorLook.haloRadius * 2)
                Fingertip(radius: CursorLook.dotRadius)
            }
        }
    }

    // Fingertip is the dot's core, and each of a pinch's two fingers.
    private struct Fingertip: View {
        let radius: Double

        var body: some View {
            Circle()
                .fill(CursorLook.accent)
                .overlay(Circle().strokeBorder(CursorLook.rim, lineWidth: CursorLook.rimWidth))
                .frame(width: radius * 2, height: radius * 2)
        }
    }

    // ScreenFrame is the glow along the screen's edges while xenon acts.
    private struct ScreenFrame: View {
        var body: some View {
            ZStack {
                Rectangle()
                    .strokeBorder(CursorLook.accent.opacity(CursorLook.frameGlowOpacity), lineWidth: CursorLook.frameGlow)
                    .blur(radius: CursorLook.frameGlow / 2)
                Rectangle()
                    .strokeBorder(CursorLook.accent.opacity(CursorLook.frameOpacity), lineWidth: CursorLook.frameWidth)
            }
        }
    }

    // Ripple spreads from the dot and fades; under Reduce Motion it only fades.
    private struct Ripple: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var spread = false

        var body: some View {
            let radius = spread || reduceMotion ? CursorLook.rippleRadius : CursorLook.dotRadius
            Circle()
                .stroke(CursorLook.accent, lineWidth: CursorLook.rippleWidth)
                .frame(width: radius * 2, height: radius * 2)
                .opacity(spread ? 0 : 1)
                .onAppear {
                    withAnimation(CursorLook.ease(CursorLook.ripple)) {
                        spread = true
                    }
                }
        }
    }

    // Trail follows the dot; under Reduce Motion it shows whole at once.
    private struct Trail: View {
        let start: CGPoint
        let end: CGPoint
        let seconds: Double
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var drawn = 0.0
        @State private var opacity = 1.0

        var body: some View {
            Path { line in
                line.move(to: start)
                line.addLine(to: end)
            }
            .trim(from: 0, to: drawn)
            .stroke(
                CursorLook.accent.opacity(CursorLook.trailOpacity), style: StrokeStyle(lineWidth: CursorLook.trailWidth, lineCap: .round)
            )
            .opacity(opacity)
            .task {
                withAnimation(reduceMotion ? nil : Animation.linear(duration: seconds)) {
                    drawn = 1
                }
                try? await Task.sleep(for: .seconds(seconds))
                withAnimation(.linear(duration: CursorLook.trailFade)) {
                    opacity = 0
                }
            }
        }
    }

    // PinchDots start where they end under Reduce Motion.
    private struct PinchDots: View {
        let out: Bool
        let seconds: Double
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var moved = false
        @State private var opacity = 1.0

        var body: some View {
            let start = out ? CursorLook.pinchNear : CursorLook.pinchFar
            let end = out ? CursorLook.pinchFar : CursorLook.pinchNear
            let apart = moved || reduceMotion ? end : start
            ZStack {
                Fingertip(radius: CursorLook.pinchDotRadius)
                    .offset(x: -apart)
                Fingertip(radius: CursorLook.pinchDotRadius)
                    .offset(x: apart)
            }
            .opacity(opacity)
            .task {
                withAnimation(.linear(duration: seconds)) {
                    moved = true
                }
                try? await Task.sleep(for: .seconds(seconds))
                withAnimation(.linear(duration: CursorLook.trailFade)) {
                    opacity = 0
                }
            }
        }
    }

    // ScrollArrows slide the scroll's way; under Reduce Motion they only fade.
    private struct ScrollArrows: View {
        let direction: String
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var gone = false

        var body: some View {
            VStack(spacing: CursorLook.chevronGap - CursorLook.chevronHeight) {
                Chevron()
                Chevron()
            }
            // Turning the up-pointing chevrons turns their slide with them.
            .offset(y: -CursorLook.arrowStart - (gone && !reduceMotion ? CursorLook.scrollTravel : 0))
            .rotationEffect(turn)
            .opacity(gone ? 0 : 1)
            .onAppear {
                withAnimation(CursorLook.ease(CursorLook.scroll)) {
                    gone = true
                }
            }
        }

        private var turn: Angle {
            switch direction {
            case "right": .degrees(90)
            case "down": .degrees(180)
            case "left": .degrees(270)
            default: .zero
            }
        }
    }

    private struct Chevron: View {
        var body: some View {
            Path { arrow in
                arrow.move(to: CGPoint(x: 0, y: CursorLook.chevronHeight))
                arrow.addLine(to: CGPoint(x: CursorLook.chevronWidth / 2, y: 0))
                arrow.addLine(to: CGPoint(x: CursorLook.chevronWidth, y: CursorLook.chevronHeight))
            }
            .stroke(CursorLook.accent, style: StrokeStyle(lineWidth: CursorLook.chevronStroke, lineCap: .round, lineJoin: .round))
            .frame(width: CursorLook.chevronWidth, height: CursorLook.chevronHeight)
        }
    }

    // Caret blinks while xenon types, except under Reduce Motion.
    private struct Caret: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var lit = true

        var body: some View {
            Rectangle()
                .frame(width: CursorLook.caretWidth, height: CursorLook.caretHeight)
                .opacity(lit ? 1 : 0)
                .task {
                    while !reduceMotion && !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(CursorLook.caretBlink))
                        lit.toggle()
                    }
                }
        }
    }

    // chipRoom is about the widest chip, as for ctrl+shift+s.
    private let chipRoom = 160.0

    // Chip flips near the far edges so it stays on the screen.
    private struct Chip<Content: View>: View {
        let at: CGPoint
        let size: CGSize
        @ViewBuilder let content: Content
        @State private var opacity = 0.0

        var body: some View {
            let left = at.x > size.width - chipRoom
            let up = at.y > size.height - CursorLook.chipOffset - CursorLook.chipHeight
            content
                .font(.system(size: CursorLook.chipTextSize))
                .foregroundStyle(CursorLook.chipText)
                .padding(.horizontal, CursorLook.chipPadding)
                .frame(height: CursorLook.chipHeight)
                .background(CursorLook.chip, in: RoundedRectangle(cornerRadius: CursorLook.chipRadius))
                .fixedSize()
                // A zero-size frame at the corner the chip hangs from.
                .frame(width: 0, height: 0, alignment: Alignment(horizontal: left ? .trailing : .leading, vertical: up ? .bottom : .top))
                .position(
                    x: at.x + (left ? -CursorLook.chipOffset : CursorLook.chipOffset),
                    y: at.y + (up ? -CursorLook.chipOffset : CursorLook.chipOffset)
                )
                .opacity(opacity)
                .task {
                    withAnimation(.linear(duration: CursorLook.chipFade)) {
                        opacity = 1
                    }
                    try? await Task.sleep(for: .seconds(CursorLook.chipFade + CursorLook.chipStay))
                    withAnimation(.linear(duration: CursorLook.chipFade)) {
                        opacity = 0
                    }
                }
        }
    }
#endif
