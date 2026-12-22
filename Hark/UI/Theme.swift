import SwiftUI

/// Deep green, ivory and brass: the colours of the icon, used everywhere.
enum Theme {
    static let ivory = Color(red: 0.957, green: 0.925, blue: 0.859)
    static let secondary = ivory.opacity(0.68)
    static let faint = ivory.opacity(0.24)
    static let hairline = ivory.opacity(0.12)
    static let brass = Color(red: 0.851, green: 0.702, blue: 0.424)
    static let ink = Color(red: 0.035, green: 0.105, blue: 0.082)
    static let warning = Color(red: 0.95, green: 0.62, blue: 0.45)
    static let background = LinearGradient(
        colors: [Color(red: 0.082, green: 0.200, blue: 0.165), ink], startPoint: .top, endPoint: .bottom)
    static let width: CGFloat = 340
}

/// The one filled button on a page.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isEnabled ? Theme.ink : Theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(isEnabled ? AnyShapeStyle(Theme.brass) : AnyShapeStyle(Theme.hairline), in: .capsule)
            .brightness(configuration.isPressed ? -0.08 : isHovered && isEnabled ? 0.05 : 0)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 28
    var isFilled = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(isEnabled ? Theme.ivory : Theme.faint)
            .frame(width: size, height: size)
            .background(Theme.ivory.opacity(configuration.isPressed ? 0.2 : isHovered || isFilled ? 0.12 : 0), in: .circle)
            .contentShape(.circle)
            .onHover { isHovered = $0 }
    }
}
