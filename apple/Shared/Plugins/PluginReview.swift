import SwiftUI

// The App Store build turns a plugin on only after the person has seen all of
// it: its code or prompt, what sets it off and every tool it may use.
#if STORE
    let reviewsBeforeOn = true
#else
    let reviewsBeforeOn = false
#endif

struct PluginReview: View {
    let plugin: Plugin
    let turnOn: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(plugin.about)
                    Text(plugin.triggers)
                        .foregroundStyle(Look.quiet)
                }
                Section(Words.Plugins.reviewTools) {
                    ForEach(plugin.tools ?? [], id: \.self) { Text(toolName($0)) }
                    if (plugin.tools ?? []).contains(where: presses) {
                        Text(Words.Plugins.reviewPresses)
                            .foregroundStyle(Look.quiet)
                    }
                }
                if let prompt = plugin.prompt {
                    Section(Words.Plugins.reviewPrompt) { Text(prompt) }
                }
                if let code = plugin.code {
                    Section(Words.Plugins.reviewCode) {
                        Text(code)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                Section {
                    Text(Words.Plugins.reviewChanged)
                        .foregroundStyle(Look.quiet)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Words.Plugins.reviewTitle(plugin.title))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Words.Common.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Words.Common.turnOn) {
                        turnOn()
                        dismiss()
                    }
                }
            }
        }
    }
}

// Reviewers and people should see in plain words that these type and tap on another device.
private func presses(_ tool: String) -> Bool {
    ["bluetooth_tap", "bluetooth_type", "bluetooth_key", "bluetooth_swipe", "use_device"].contains(tool)
}
