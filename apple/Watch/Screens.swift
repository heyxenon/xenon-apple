import SwiftUI

struct Home: View {
    let device: Device
    @AppStorage("aiAgreed") private var aiAgreed = false

    var body: some View {
        if device.name != nil && !aiAgreed {
            AINotice { aiAgreed = true }
        } else if device.name != nil {
            Joined(device: device)
        } else if let error = device.error {
            Note(Words.Join.couldnt, action: Words.Watch.tryNow, act: device.start) {
                // A join that timed out has no more to say than the title.
                if error != Words.Join.couldnt {
                    Hint(error)
                }
            }
        } else if let code = device.code {
            AddByCode(removed: device.removed, code: code)
        } else {
            Note(Words.Join.joining) {
                ProgressView()
            }
        }
    }
}

// A watch has no browser, so it shows a code to type on a device already in the network.
private struct AddByCode: View {
    let removed: Bool
    let code: String

    var body: some View {
        Note(removed ? Words.Watch.removed : Words.Watch.addTitle) {
            Text(code.prefix(code.count / 2) + " " + code.suffix(code.count - code.count / 2))
                .font(.title2.monospacedDigit())
                .foregroundStyle(Look.brand)
                // Read digit by digit, not as two numbers.
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
            Hint(Words.Watch.codeHow)
            Hint(Words.Watch.getXenon)
        }
    }
}

// Before the first question: where it goes, and that AI can be wrong.
private struct AINotice: View {
    let agree: () -> Void

    var body: some View {
        Note(Words.Start.aiTitle, action: Words.Start.aiAgree, act: agree) {
            Hint(Words.Start.aiAnswerer)
            Hint(Words.Start.aiWrong)
        }
    }
}

private struct Joined: View {
    let device: Device

    var body: some View {
        List {
            Mark(size: 40, draws: true)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            if device.peers.isEmpty {
                Hint(Words.Devices.alone)
                    .listRowBackground(Color.clear)
            }
            if let answerer = device.answerer, !answerer.state.model.isEmpty {
                NavigationLink(value: Place.ask) {
                    Row(Words.Chat.askLabel, detail: Words.Model.answers(answerer.shownName))
                }
            }
            if !device.thinkOn.isEmpty {
                TalkButton(talk: device.talk, device: device.thinkOn, answerer: device.answerer?.shownName ?? device.thinkOn)
            }
            NavigationLink(value: Place.devices) {
                Row(Words.Devices.title, detail: Words.Devices.onlineCount(device.peers.count))
            }
        }
    }
}

// Talks to the device that answers; the line under it says how the talk is, or why it failed.
private struct TalkButton: View {
    let talk: Talk
    let device: String
    let answerer: String

    var body: some View {
        Button {
            talk.talk(!talk.talking, to: device)
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(talk.talking ? Words.Voice.stopTalking : Words.Voice.talk)
                    Text(state)
                        .font(.footnote)
                        .foregroundStyle(talk.line == nil ? Look.quiet : Look.fail)
                        .lineLimit(3)
                }
            } icon: {
                Image(systemName: talk.talking ? "stop.fill" : "mic")
            }
        }
    }

    private var state: String {
        if let line = talk.line { return line }
        if talk.speaking { return Words.Voice.speaking }
        if talk.talking { return Words.Voice.listening }
        return Words.Model.answers(answerer)
    }
}

// The network's devices, to pick the one that answers.
struct Devices: View {
    let device: Device

    var body: some View {
        List {
            Section(Words.Model.whoAnswers) {
                ForEach(devices) { peer in
                    let answers = !peer.state.model.isEmpty
                    Button {
                        device.thinkOn = peer.name
                    } label: {
                        HStack {
                            Row(peer.shownName, detail: answers ? Words.Devices.answersWith(peer.state.model) : Words.Model.none)
                            if device.thinkOn == peer.name {
                                Spacer()
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Look.brand)
                            }
                        }
                    }
                    .disabled(!answers)
                }
            }
            if devices.isEmpty {
                Hint(Words.Devices.alone)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Words.Devices.title)
    }

    // Every device running xenon, those that answer first.
    private var devices: [Device.Peer] {
        device.peers
            .filter { !$0.state.platform.isEmpty }
            .sorted { !$0.state.model.isEmpty && $1.state.model.isEmpty }
    }
}

// Asks the device that answers, by voice or by typing, and shows its reply.
struct Ask: View {
    let device: Device

    var body: some View {
        let chat = device.chat
        let answerer = device.answerer?.shownName ?? device.thinkOn
        ScrollView {
            VStack(alignment: .leading, spacing: Look.Space.s) {
                if chat.asked.isEmpty {
                    Hint(Words.Chat.empty)
                } else {
                    Text(chat.asked)
                        .foregroundStyle(Look.quiet)
                }
                if !chat.reply.isEmpty {
                    Text(chat.reply)
                } else if chat.answering {
                    HStack {
                        ProgressView()
                            .frame(width: 20)
                        Text(Words.Chat.workingOn(answerer))
                            .font(.footnote)
                    }
                }
                if let failure = chat.failure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(Look.fail)
                    Button(Words.Common.tryAgain) { chat.tryAgain(to: device.thinkOn) }
                }
                TextFieldLink(prompt: Text(Words.Chat.ask)) {
                    Label(Words.Chat.askLabel, systemImage: "mic")
                } onSubmit: { text in
                    chat.send(text, to: device.thinkOn)
                }
                .disabled(chat.answering)
                if !chat.asked.isEmpty && !chat.answering {
                    Button(Words.Chat.new, action: chat.new)
                }
                Hint(Words.Chat.fromAi)
            }
        }
        .navigationTitle(answerer)
    }
}

// A screen with xenon's mark, a line, more under it, and maybe one action.
struct Note<More: View>: View {
    let words: String
    let action: String
    let act: () -> Void
    let more: More

    init(_ words: String, action: String = "", act: @escaping () -> Void = {}, @ViewBuilder more: () -> More) {
        self.words = words
        self.action = action
        self.act = act
        self.more = more()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Look.Space.s) {
                Mark(size: 48, draws: true)
                Text(words)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                more
                if !action.isEmpty {
                    Button(action, action: act)
                }
            }
        }
    }
}

private struct Hint: View {
    let words: String

    init(_ words: String) {
        self.words = words
    }

    var body: some View {
        Text(words)
            .font(.footnote)
            .foregroundStyle(Look.quiet)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

// Shaped like the Wear OS watch's buttons: a line, and a quieter one under it.
private struct Row: View {
    let title: String
    let detail: String

    init(_ title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .lineLimit(1)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Look.quiet)
                .lineLimit(1)
        }
    }
}
