import SwiftUI

// The Model page's Voice: the wake word, answering only the person's voice
// and teaching it, and on the Mac the natural voice; the iPhone speaks in
// its own.
struct VoiceSection: View {
    let voice: Voice

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { voice.wake }, set: voice.setWake)) {
                Text(Words.Voice.wake)
                if let wakeLine {
                    Text(wakeLine)
                }
            }
            Toggle(Words.Voice.onlyMine, isOn: Binding(get: { voice.onlyMine }, set: voice.setOnlyMine))
            Button(voice.taught ? Words.Voice.teachRedo : Words.Voice.teach, action: voice.openTeaching)
            #if os(macOS)
                Toggle(isOn: Binding(get: { voice.natural }, set: voice.setNatural)) {
                    Text(Words.Voice.natural)
                    Text(voice.noNatural ?? Words.Voice.naturalAbout)
                }
            #endif
        } header: {
            Text(Words.Voice.title)
        } footer: {
            Text(Words.Voice.teachPrivate)
        }
    }

    // Why hearing can't, or how it gets ready; else, on the iPhone, that it
    // listens only while open, and on the Mac, that it listens.
    private var wakeLine: String? {
        #if os(iOS)
            voice.line ?? Words.Voice.wakeWhileOpen
        #else
            voice.line ?? (voice.wake ? Words.Voice.listeningForWake : nil)
        #endif
    }
}
