import SwiftUI

// xenon's mark as a status light: a blue glow that grows with the person's
// voice while it hears, green pulsing while it speaks, amber breathing while
// it works, a violet ring while it needs the person, and dimmed while idle.
struct Orb: View {
    enum Mood: Equatable {
        case idle, working, asking, speaking
        case hearing(Float)  // how loud, 0 to 1
    }

    let mood: Mood
    var size: CGFloat = 24
    var mark: CGFloat = 20
    @State private var beat = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let glow {
                Circle()
                    .fill(glow)
                    .blur(radius: size / 4)
                    .opacity(strength)
            }
            if mood == .asking {
                Circle()
                    .strokeBorder(Look.ask, lineWidth: 2)
            }
            Mark(size: mark)
                .opacity(mood == .idle ? 0.5 : 1)
        }
        .frame(width: size, height: size)
        .scaleEffect(reduceMotion ? 1 : scale)
        .animation(.linear(duration: 0.05), value: mood)
        .accessibilityHidden(true)
        .onChange(of: period, initial: true) {
            beat = false
            guard let period, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true)) {
                beat = true
            }
        }
    }

    private var glow: Color? {
        switch mood {
        case .hearing: Look.hear
        case .working: Look.work
        case .speaking: Look.speak
        case .idle, .asking: nil
        }
    }

    private var strength: Double {
        switch mood {
        case .hearing(let level): 0.3 + 0.7 * Double(level)
        case .speaking: beat ? 0.8 : 0.4
        default: beat ? 0.8 : 0.2
        }
    }

    private var scale: CGFloat {
        switch mood {
        case .hearing(let level): 1 + 0.25 * CGFloat(level)
        case .speaking: beat ? 1.08 : 0.95
        default: 1
        }
    }

    // How long one breath or pulse takes, for the moods that move by themselves.
    private var period: Double? {
        switch mood {
        case .working: Look.Motion.breathe
        case .speaking: Look.Motion.pulse
        default: nil
        }
    }
}

// The orb while talking or teaching: speaking, working on the turn, or
// hearing the person at the mic's level. Its own view, so the level redraws
// only the orb.
struct VoiceOrb: View {
    let voice: Voice
    var working = false
    var size: CGFloat = 24
    var mark: CGFloat = 20

    var body: some View {
        Orb(mood: mood, size: size, mark: mark)
    }

    private var mood: Orb.Mood {
        if voice.speaking {
            return .speaking
        }
        return working && voice.words.isEmpty ? .working : .hearing(voice.level)
    }
}
