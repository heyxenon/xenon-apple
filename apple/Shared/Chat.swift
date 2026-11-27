import SwiftUI
#if os(macOS)
import KeyboardShortcuts
#endif
import Valet
import Xenon

// One chat per launch. TODO: chat list, history, voice.
@Observable
final class Chat {
    @Observable
    final class Turn: Identifiable {
        let text: String
        var thought = ""
        var reply = ""
        var error: String?
        var done = false

        init(text: String) {
            self.text = text
        }
    }

    private let id = UUID().uuidString
    var turns: [Turn] = []
    var answering: Bool { turns.last.map { !$0.done } ?? false }
    @ObservationIgnored var xenon: BindXenon?

    func ask(_ text: String) {
        let turn = Turn(text: text)
        turns.append(turn)
        do {
            let args = try JSONSerialization.data(withJSONObject: ["chat": id, "text": text])
            _ = try xenon?.call("ask", args: String(decoding: args, as: UTF8.self))
        } catch {
            turn.error = error.localizedDescription
            turn.done = true
        }
    }

    func stop() {
        _ = try? xenon?.call("stop", args: "{}")
    }

    func onEvent(_ topic: String, _ body: Data) {
        guard let turn = turns.last, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return }
        switch topic {
        case "step":
            for part in json["parts"] as? [[String: Any]] ?? [] {
                let text = part["text"] as? String ?? ""
                if part["thought"] as? Bool == true {
                    turn.thought += text
                } else {
                    turn.reply += text
                }
            }
        case "done":
            turn.error = json["error"] as? String
            turn.done = true
        default:
            break
        }
    }
}

struct ChatView: View {
    let chat: Chat
    let gate: Gate
    let changeModel: () -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(chat.turns) { turn in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(turn.text).bold()
                            if !turn.thought.isEmpty {
                                Text(turn.thought).font(.footnote).foregroundStyle(.secondary)
                            }
                            Text(turn.reply)
                            if let error = turn.error {
                                Text(error).foregroundStyle(.red)
                            }
                        }
                    }
                    if !gate.missing.isEmpty && !chat.answering {
                        Button("Continue") {
                            gate.continued()
                            chat.ask("Continue.")
                        }
                    }
                }
            }
            HStack {
                TextField("Message", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($typing)
                    .onSubmit(send)
                    #if os(macOS)
                    .onGlobalKeyboardShortcut(.xenon, type: .keyUp) { typing = true }
                    #endif
                    // A window the shortcut opens starts with the box focused.
                    .defaultFocus($typing, true)
                if chat.answering {
                    Button("Stop", action: chat.stop)
                } else {
                    Button("Send", action: send).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            Button("Change model", action: changeModel)
        }
    }

    private func send() {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !chat.answering else { return }
        chat.ask(message)
        text = ""
    }
}

// Provider is an entry from Call("models").
struct Provider: Decodable, Identifiable {
    struct Model: Decodable, Identifiable {
        let id: String
        let name: String
    }

    let id: String
    let name: String
    let models: [Model]
}

struct ModelPicker: View {
    let providers: [Provider]
    let onPicked: (_ provider: String, _ model: String, _ key: String) throws -> Void
    @State private var provider: String?
    @State private var model: String?
    @State private var key = ""
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Model").font(.headline)
            Picker("Provider", selection: $provider) {
                Text("Choose…").tag(String?.none)
                ForEach(providers) { Text($0.name).tag(Optional($0.id)) }
            }
            .onChange(of: provider) { model = nil }
            if let models = providers.first(where: { $0.id == provider })?.models {
                Picker("Model", selection: $model) {
                    Text("Choose…").tag(String?.none)
                    ForEach(models) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            SecureField("API key", text: $key).textFieldStyle(.roundedBorder)
            Button("Save") {
                guard let provider, let model else { return }
                do {
                    try onPicked(provider, model, key)
                } catch {
                    failure = error.localizedDescription
                }
            }
            .disabled(provider == nil || model == nil || key.isEmpty)
            if let failure {
                Text(failure).foregroundStyle(.red)
            }
        }
    }
}

// API keys, stored in the Keychain.
let keys = Valet.valet(with: Identifier(nonEmpty: "xenon")!, accessibility: .afterFirstUnlock)
