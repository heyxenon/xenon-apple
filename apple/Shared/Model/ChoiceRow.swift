import SwiftUI

// A row to choose: a device's badge or an icon, a name with a line under
// it, and on the right a check on the chosen one.
struct ChoiceRow: View {
    enum Mark { case none, chosen }

    var device: String?
    var icon: String? // an icon's image name, such as "key", where a device's badge goes
    var online = true
    let title: String
    let detail: String?
    var failed = false // the line says why it failed
    let mark: Mark
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.Space.m) {
                if let device {
                    DeviceBadge(icon: device, online: online)
                } else if let icon {
                    Image(icon)
                        .foregroundStyle(Look.quiet)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail {
                        Text(detail)
                            .font(.look(.caption))
                            .foregroundStyle(failed ? Look.fail : Look.quiet)
                    }
                }
                Spacer(minLength: Look.Space.s)
                if mark == .chosen {
                    Image("check")
                        .foregroundStyle(Look.link)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mark == .chosen ? .isSelected : [])
    }
}
