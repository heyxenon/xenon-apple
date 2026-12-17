import SwiftUI

// A row to choose: a device's badge or an icon, a name with a line under
// it, and on the right a check on the chosen one, then trailing, such as
// Start or a chevron.
struct ChoiceRow<Trailing: View>: View {
    var device: String?
    var icon: String?  // an icon's image name, such as "key", where a device's badge goes
    var online = true
    let title: String
    let detail: String?
    var failed = false  // the line says why it failed
    let mark: ChoiceMark
    let action: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: Look.Space.m) {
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
            trailing()
        }
    }
}

extension ChoiceRow where Trailing == EmptyView {
    init(
        device: String? = nil, icon: String? = nil, online: Bool = true, title: String, detail: String?,
        failed: Bool = false, mark: ChoiceMark, action: @escaping () -> Void
    ) {
        self.init(device: device, icon: icon, online: online, title: title, detail: detail, failed: failed, mark: mark, action: action) {
            EmptyView()
        }
    }
}

// The check on the chosen row.
enum ChoiceMark { case none, chosen }

// A chevron at a row's end, for a row that opens a page.
struct RowChevron: View {
    var body: some View {
        Image("chevron-right")
            .foregroundStyle(Look.quiet)
    }
}
