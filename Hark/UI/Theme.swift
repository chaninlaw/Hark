import SwiftUI

/// Graphite, off-white and lime: the colours of the icon, used everywhere.
enum Theme {
    static let text = Color(red: 0.949, green: 0.953, blue: 0.933)
    static let secondary = text.opacity(0.68)
    static let faint = text.opacity(0.24)
    static let hairline = text.opacity(0.12)
    static let accent = Color(red: 0.784, green: 0.902, blue: 0.290)
    static let ink = Color(red: 0.071, green: 0.075, blue: 0.071)
    static let warning = Color(red: 1.0, green: 0.604, blue: 0.361)
    static let background = LinearGradient(
        colors: [Color(red: 0.173, green: 0.176, blue: 0.173), ink], startPoint: .top, endPoint: .bottom)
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
            .background(isEnabled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.hairline), in: .capsule)
            .brightness(configuration.isPressed ? -0.08 : isHovered && isEnabled ? 0.05 : 0)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 28
    /// Symbols with a number inside need more room to be read.
    var symbolScale: CGFloat = 0.44
    var isFilled = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * symbolScale, weight: .medium))
            .foregroundStyle(isEnabled ? Theme.text : Theme.faint)
            .frame(width: size, height: size)
            .background(Theme.text.opacity(configuration.isPressed ? 0.2 : isHovered || isFilled ? 0.12 : 0), in: .circle)
            .contentShape(.circle)
            .onHover { isHovered = $0 }
    }
}

/// A quiet action in a line of text.
struct LinkButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Theme.accent.opacity(configuration.isPressed ? 0.7 : 1))
            .underline(isHovered)
            .contentShape(.rect.inset(by: -6))
            .onHover { isHovered = $0 }
    }
}
