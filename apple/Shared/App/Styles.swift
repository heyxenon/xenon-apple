import SwiftUI

extension Font {
    // A text style in Inter at the shared size, so text matches the other apps and still follows Dynamic Type.
    static func look(_ style: Font.TextStyle) -> Font {
        let font = Font.custom(Look.font, size: lookSize(style), relativeTo: style)
        return style == .headline ? font.weight(.semibold) : font
    }

    private static func lookSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle, .title: Look.TextSize.display
        case .title2, .title3: Look.TextSize.title
        case .subheadline, .footnote: Look.TextSize.quiet
        case .caption, .caption2: Look.TextSize.caption
        default: Look.TextSize.body
        }
    }
}

// The one main action on a screen, in ink, as on every platform; SwiftUI's prominent button can't take a dark label.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.look(.body).weight(.medium))
            .foregroundStyle(Look.onStrong)
            .padding(.horizontal, Look.Space.l)
            .frame(minHeight: target)
            .background(Look.strong, in: RoundedRectangle(cornerRadius: Look.Radius.control, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

// A round ink button holding one icon, as the message box's Send and Stop;
// unlit, a quiet one, as the mic while it's off.
struct RoundButtonStyle: ButtonStyle {
    var lit = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .foregroundStyle(lit ? Look.onStrong : Look.ink)
            .frame(width: roundSize, height: roundSize)
            .background(!isEnabled ? Look.disabled : lit ? Look.strong : Look.round, in: Circle())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Circle())
    }
}

extension ButtonStyle where Self == RoundButtonStyle {
    static var round: RoundButtonStyle { RoundButtonStyle() }

    static func round(lit: Bool) -> RoundButtonStyle { RoundButtonStyle(lit: lit) }
}

#if os(macOS)
    private let target = Look.Target.mac
    private let roundSize = Look.Target.desktop
#else
    private let target = Look.Target.iphone
    private let roundSize = Look.Target.iphone
#endif

extension View {
    // A page of rows keeps to a column that reads well, centred in a window
    // as wide as an iPad's, with the page's background on both sides.
    func readableWidth() -> some View {
        GeometryReader { page in
            let side = (page.size.width - readableColumn) / 2
            self.contentMargins(.horizontal, side > 0 ? side : nil, for: .scrollContent)
        }
    }
}

private let readableColumn: CGFloat = 640
