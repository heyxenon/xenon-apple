import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct XenonLive: WidgetBundle {
    var body: some Widget {
        TypingLive()
    }
}

// The Lock Screen and Dynamic Island say which device types on this iPhone,
// with Stop, while the person is in another app.
struct TypingLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TypingAttributes.self) { context in
            TypingRow(device: context.attributes.device)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    TypingRow(device: context.attributes.device)
                }
            } compactLeading: {
                Image(systemName: "keyboard")
            } compactTrailing: {
                Text(context.attributes.device)
                    .lineLimit(1)
            } minimal: {
                Image(systemName: "keyboard")
            }
        }
    }
}

private struct TypingRow: View {
    let device: String

    var body: some View {
        HStack {
            Image(systemName: "keyboard")
                .accessibilityHidden(true)
            Text(Words.Control.controllingThisIphone(device))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(Words.Common.stop, intent: StopTyping())
        }
    }
}
