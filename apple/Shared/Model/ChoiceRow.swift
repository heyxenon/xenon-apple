import SwiftUI

// A row to choose: a device's icon when it is one, a name with a line under
// it, and on the right a check on the chosen one or a spinner while it loads.
struct ChoiceRow: View {
    enum Mark { case none, chosen, loading }

    var icon: String?
    var online = true
    let title: String
    let detail: String?
    var failed = false // the line says why it failed
    let mark: Mark
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.Space.m) {
                if let icon {
                    DeviceBadge(icon: icon, online: online)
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
                switch mark {
                case .chosen:
                    Image("check")
                        .foregroundStyle(Look.link)
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                case .none:
                    EmptyView()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mark == .chosen ? .isSelected : [])
    }
}
