import SwiftUI
import UIKit

/// Design tokens for the app. Surfaces stack from a near-black canvas to
/// slightly lifted cards, each separated by a hairline stroke instead of hard
/// borders, so amounts stay the brightest thing on screen.
enum Theme {
    static let accent = adaptive(
        lightRed: 0.00, lightGreen: 0.52, lightBlue: 0.42,
        darkRed: 0.30, darkGreen: 0.85, darkBlue: 0.66
    )
    static let warning = adaptive(
        lightRed: 0.78, lightGreen: 0.42, lightBlue: 0.05,
        darkRed: 0.98, darkGreen: 0.66, darkBlue: 0.26
    )
    static let leak = adaptive(
        lightRed: 0.84, lightGreen: 0.36, lightBlue: 0.16,
        darkRed: 1.00, darkGreen: 0.56, darkBlue: 0.36
    )
    static let positive = adaptive(
        lightRed: 0.00, lightGreen: 0.50, lightBlue: 0.34,
        darkRed: 0.42, darkGreen: 0.88, darkBlue: 0.66
    )

    /// Page background: dark charcoal in dark mode, warm paper in light mode.
    static let background = adaptive(
        lightRed: 0.955, lightGreen: 0.960, lightBlue: 0.968,
        darkRed: 0.055, darkGreen: 0.063, darkBlue: 0.071
    )
    /// Card surface, deliberately one step above the canvas (#141619 in dark).
    static let surface = adaptive(
        lightRed: 1.000, lightGreen: 1.000, lightBlue: 1.000,
        darkRed: 0.078, darkGreen: 0.086, darkBlue: 0.098
    )
    static let surfaceElevated = adaptive(
        lightRed: 0.972, lightGreen: 0.976, lightBlue: 0.984,
        darkRed: 0.110, darkGreen: 0.121, darkBlue: 0.137
    )
    static let chipBackground = adaptive(
        lightRed: 0.925, lightGreen: 0.932, lightBlue: 0.944,
        darkRed: 0.135, darkGreen: 0.146, darkBlue: 0.163
    )
    static let stroke = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.07)
            : UIColor(white: 0, alpha: 0.08)
    })

    static let cornerRadius: CGFloat = 20
    static let compactRadius: CGFloat = 14
    static let cardPadding: CGFloat = 18
    static let sectionSpacing: CGFloat = 14
    static let minimumTouchTarget: CGFloat = 44

    private static func adaptive(
        lightRed: CGFloat,
        lightGreen: CGFloat,
        lightBlue: CGFloat,
        darkRed: CGFloat,
        darkGreen: CGFloat,
        darkBlue: CGFloat
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            return UIColor(
                red: isDark ? darkRed : lightRed,
                green: isDark ? darkGreen : lightGreen,
                blue: isDark ? darkBlue : lightBlue,
                alpha: 1
            )
        })
    }
}

// MARK: - Card surfaces

/// Rounded, softly elevated surface with a hairline border. Content is padded
/// and pinned to the leading edge so cards line up regardless of content size.
private struct CardSurface<Background: ShapeStyle>: ViewModifier {
    let background: Background
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                background,
                in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.stroke, lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.16), radius: 16, x: 0, y: 8)
    }
}

extension View {
    func cardSurface(padding: CGFloat = Theme.cardPadding) -> some View {
        modifier(CardSurface(background: Theme.surface, padding: padding))
    }

    func cardSurface<Background: ShapeStyle>(
        _ background: Background,
        padding: CGFloat = Theme.cardPadding
    ) -> some View {
        modifier(CardSurface(background: background, padding: padding))
    }
}

// MARK: - Button styles

/// Subtle tactile feedback for chips, pills, and tappable rows. Keeps the full
/// hit area and only scales the label, so layout never jumps.
struct PressableButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Full-width primary action used for Save / Log expense.
struct PrimaryActionButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(Color.black.opacity(0.9))
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.78 : 1))
            )
            .shadow(color: tint.opacity(0.28), radius: 14, x: 0, y: 6)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Section headings

struct CardHeader: View {
    let title: String
    var caption: String?
    var systemImage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityElement(children: .combine)
    }
}

/// Keyboard toolbar shared by every screen with text entry. 44pt tall so it is
/// comfortable to hit and VoiceOver-friendly.
struct KeyboardDoneToolbar: ToolbarContent {
    let title: String
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button(title, action: action)
                .font(.body.weight(.semibold))
                .frame(minHeight: Theme.minimumTouchTarget)
        }
    }
}
