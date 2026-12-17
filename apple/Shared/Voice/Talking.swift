import SwiftUI

// The mic: it talks with xenon in the chat on screen, lit while talking, and
// stops.
struct MicButton: View {
    let voice: Voice

    var body: some View {
        let name = voice.talking ? Words.Voice.stopTalking : Words.Voice.talk
        Button {
            voice.talk(!voice.talking)
        } label: {
            Label(name, image: "mic")
        }
        .accessibilityLabel(name)
        .buttonStyle(.round(lit: voice.talking))
    }
}

// While talking: what the person says as xenon hears it, else what xenon
// does: getting ready, not answering another voice, speaking, working on
// the turn, or listening.
struct VoiceLine: View {
    let voice: Voice
    let chat: OpenChat

    var body: some View {
        Group {
            if !voice.words.isEmpty {
                Text(voice.words)
                    .truncationMode(.head)  // the newest words show
            } else if let quiet {
                Text(quiet)
                    .foregroundStyle(Look.quiet)
            } else {
                Text(chat.currentTool.map(toolName) ?? Words.Chat.working)
            }
        }
        .lineLimit(1)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var quiet: String? {
        if let line = voice.line {
            return line
        }
        if voice.notYou {
            return Words.Voice.notYou
        }
        if voice.speaking {
            return Words.Voice.cutIn
        }
        return chat.running ? nil : Words.Voice.listening
    }
}

// Above the message box while not talking: how hearing gets ready, or why
// xenon can't hear.
struct HearingLine: View {
    let voice: Voice

    var body: some View {
        if !voice.talking, let line = voice.line {
            Text(line)
                .font(.look(.callout))
                .foregroundStyle(Look.quiet)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
