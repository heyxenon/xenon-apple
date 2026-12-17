import SwiftUI

// Something to turn on, such as a permission: its icon and name. One still
// off is tinted, and clicking it turns it on; one that's on has a small check,
// and clicking it turns it off only when turnsOff.
struct OnRow: View {
    let icon: String
    let title: String
    let allowed: Bool
    var then: String?  // what a click does instead of turning it on, e.g. Reopen
    var turnsOff = false
    let action: () -> Void

    var body: some View {
        Button {
            if !allowed || turnsOff {
                action()
            }
        } label: {
            HStack(spacing: Look.Space.m) {
                Image(icon)
                    .foregroundStyle(allowed ? Look.quiet : Look.link)
                Text(title)
                Spacer(minLength: Look.Space.s)
                if allowed {
                    Image("check")
                        .foregroundStyle(Look.quiet)
                } else if let then {
                    Text(then)
                        .foregroundStyle(Look.link)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(allowed ? nil : Look.link.opacity(0.08))
    }
}
