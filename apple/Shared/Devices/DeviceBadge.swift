import SwiftUI

// A device's icon in a ring that is green while it's online.
struct DeviceBadge: View {
    let icon: String
    let online: Bool
    @ScaledMetric private var size: CGFloat = 36

    var body: some View {
        Image(icon)
            .foregroundStyle(online ? Look.ink : Look.quiet)
            .frame(width: size, height: size)
            .background(Look.container, in: Circle())
            .overlay {
                Circle().strokeBorder(online ? Look.ok : Look.outline, lineWidth: 2)
            }
            .accessibilityHidden(true)
    }
}

// By the kind a device told the network, whose names match the icons', else
// by its system as Tailscale names it.
func deviceIcon(os: String, kind: String) -> String {
    switch kind {
    case "phone", "tablet", "watch", "tv", "laptop", "desktop", "server": return kind
    default: break
    }
    switch os {
    case "macOS": return "laptop"
    case "iOS", "android": return "phone"
    case "windows", "linux": return "desktop"
    default: return "devices"
    }
}

// This device's own icon.
#if os(macOS)
let thisDeviceIcon = "laptop"
#else
let thisDeviceIcon = "phone"
#endif
