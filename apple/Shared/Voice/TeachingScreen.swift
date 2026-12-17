import AVFoundation
import SwiftUI

// Teaching xenon the person's voice: what it is and Start; then each take,
// "Hey xenon" or a sentence to read out, with the mic's level and each kept
// take ticked off; then done, and whether xenon knows the person's wake yet.
// Go listens for each take by itself.
struct TeachingScreen: View {
    let voice: Voice
    @State private var shown = 0  // the take on screen; it moves on once the last one's tick has shown
    @State private var good = false  // the take on screen was kept
    @Environment(\.dismiss) private var dismiss

    private enum Stage { case intro, take, done }

    private var lesson: Lesson { voice.lesson }

    private var stage: Stage {
        if good {
            return .take
        }
        if lesson.done {
            return .done
        }
        return voice.teaching ? .take : .intro
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.l) {
            top
            Group {
                switch stage {
                case .intro: intro
                case .take: take
                case .done: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(Look.Space.xl)
        .background(Look.canvas)
        #if os(macOS)
            .frame(width: 520, height: 600)
        #endif
        .onChange(of: lesson.takes) { was, now in
            if now > was { kept() } else { shown = now }
        }
        .onDisappear {
            if voice.teaching { voice.teach(false) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: good) { _, now in now }
    }

    // Close, and while taking: the steps, phrases then sentences, and which
    // one this is.
    private var top: some View {
        HStack(spacing: Look.Space.m) {
            Button(action: { dismiss() }) {
                Label(Words.Common.close, image: "close")
            }
            .buttonStyle(.round(lit: false))
            .keyboardShortcut(.cancelAction)
            if stage == .take {
                steps
                Spacer(minLength: 0)
                Text(Words.Voice.teachStep(String(shown + 1), String(lesson.of)))
                    .font(.look(.subheadline))
                    .foregroundStyle(Look.quiet)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private var steps: some View {
        HStack(spacing: Look.Space.s) {
            ForEach([0..<lesson.phrases, lesson.phrases..<lesson.of], id: \.lowerBound) { group in
                HStack(spacing: 3) {
                    ForEach(group, id: \.self) { k in
                        Capsule()
                            .fill(k < lesson.takes ? Look.strong : k == shown ? Look.quiet : Look.raised)
                            .frame(width: 16, height: 4)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.Space.l) {
                Mark(size: 48)
                Text(Words.Voice.teach)
                    .font(.look(.title))
                    .fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                Text(Words.Voice.teachSay)
                Text(voice.line ?? Words.Voice.teachQuiet)
                    .font(.look(.subheadline))
                    .foregroundStyle(Look.quiet)
                if let mic = Sound.mic {
                    Text(Words.Voice.usingMic(mic))
                        .font(.look(.subheadline))
                        .foregroundStyle(Look.quiet)
                }
                HStack {
                    if AVAudioApplication.shared.recordPermission == .denied {
                        MicSettingsButton()
                    }
                    Spacer()
                    Button(Words.Common.start) { voice.teach(true) }
                        .buttonStyle(.primary)
                        .keyboardShortcut(.defaultAction)
                }
                Text(Words.Voice.teachPrivate)
                    .font(.look(.footnote))
                    .foregroundStyle(Look.quiet)
            }
            .frame(maxWidth: 480, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    // "Hey xenon" big, or the sentence to read out; the orb; then whether
    // it was kept, or that it listens.
    private var take: some View {
        let phrase = shown < lesson.phrases
        let line = lesson.lines.indices.contains(shown - lesson.phrases) ? lesson.lines[shown - lesson.phrases] : ""
        return VStack(alignment: phrase ? .center : .leading, spacing: Look.Space.l) {
            Spacer(minLength: 0)
            if phrase {
                Text(Words.Voice.phrase)
                    .font(.look(.largeTitle))
                    .fontWeight(.semibold)
            } else {
                Text(Words.Voice.teachRead)
                    .foregroundStyle(Look.quiet)
                Text(line)
                    .font(.look(.title2))
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ZStack {
                if good {
                    Image("check")
                        .resizable()
                        .frame(width: 60, height: 60)
                        .foregroundStyle(Look.ok)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    VoiceOrb(voice: voice, size: 160, mark: 64)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            Text(good ? Words.Voice.teachGood : voice.line ?? Words.Voice.listening)
                .font(.look(.title3))
                .fontWeight(good ? .semibold : .regular)
                .foregroundStyle(good ? Look.ink : Look.quiet)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(phrase ? .center : .leading)
        .frame(maxWidth: .infinity)
    }

    private var done: some View {
        VStack(spacing: Look.Space.l) {
            Spacer(minLength: 0)
            Image("check")
                .resizable()
                .frame(width: 60, height: 60)
                .foregroundStyle(Look.ok)
                .accessibilityHidden(true)
            Text(Words.Voice.taught)
                .font(.look(.title))
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            if voice.notYou {
                Text(Words.Voice.teachNotYou)
                Button(Words.Voice.teachRedo) { voice.teach(true) }
                    .buttonStyle(.primary)
            } else {
                Text(Words.Voice.teachTry)
                    .foregroundStyle(Look.quiet)
            }
            Button(Words.Common.done) { dismiss() }
                .keyboardShortcut(.defaultAction)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    // kept ticks the take off, then moves on to the next, saying it for
    // VoiceOver.
    private func kept() {
        withAnimation(.timingCurve(Look.Curve.ease, duration: Look.Motion.move)) { good = true }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.timingCurve(Look.Curve.ease, duration: Look.Motion.move)) {
                good = false
                shown = lesson.takes
            }
            if !lesson.done {
                AccessibilityNotification.Announcement(
                    Words.Voice.teachGood + ". " + Words.Voice.teachStep(String(shown + 1), String(lesson.of))
                ).post()
            }
        }
    }
}

// Opens where the person allows xenon the microphone.
private struct MicSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(Words.Common.openSettings) {
            #if os(macOS)
                openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            #else
                openURL(URL(string: UIApplication.openSettingsURLString)!)
            #endif
        }
    }
}

extension View {
    // teaches shows the teaching screen while voice asks for it: a sheet on
    // the Mac, the whole screen on iPhone.
    func teaches(_ voice: Voice) -> some View {
        let shown = Binding(get: { voice.showsTeaching }, set: { voice.showsTeaching = $0 })
        #if os(macOS)
            return sheet(isPresented: shown) { TeachingScreen(voice: voice) }
        #else
            return fullScreenCover(isPresented: shown) { TeachingScreen(voice: voice) }
        #endif
    }
}
