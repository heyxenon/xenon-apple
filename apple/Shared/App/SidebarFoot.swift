import SwiftUI

// Devices, Model, Permissions, Plugins and General, pinned under the chats, and the version.
struct SidebarFoot: View {
    let page: Page?
    let open: (Page) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.xs) {
            Divider()
                .padding(.bottom, Look.Space.xs)
            FootRow(icon: "devices", title: Words.Devices.title, selected: page == .devices) {
                open(.devices)
            }
            FootRow(icon: "model", title: Words.Model.label, selected: page == .model) {
                open(.model)
            }
            FootRow(icon: "permissions", title: Words.Permissions.title, selected: page == .permissions) {
                open(.permissions)
            }
            #if !STORE
                FootRow(icon: "plugins", title: Words.Plugins.title, selected: page == .plugins) {
                    open(.plugins)
                }
            #endif
            FootRow(icon: "settings", title: Words.General.title, selected: page == .general) {
                open(.general)
            }
            Text(Words.App.version(Bundle.main.shortVersion))
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
                .padding(.horizontal, Look.Space.m)
                .padding(.top, Look.Space.xs)
        }
        .padding(Look.Space.s)
        .background(.bar)
    }
}

// One page in the foot: its icon and its name.
private struct FootRow: View {
    let icon: String
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, image: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Look.Space.m)
                .padding(.vertical, Look.Space.s)
                .background(selected ? Look.selection : .clear, in: RoundedRectangle(cornerRadius: Look.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
