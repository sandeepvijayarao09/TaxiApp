//
//  Theme.swift
//  TaxiApp
//
//  Every colour, radius, gap and button style in the app is defined here and
//  nowhere else. Two reasons:
//
//  1. A screen that writes `Color.black` is making a decision on its own, and
//     seven screens making their own decisions is how an app ends up with four
//     shades of grey and three corner radii. A screen should ask for a *role*
//     ("primary action", "danger") and let this file decide what that looks
//     like.
//  2. Restyling then costs one file instead of seven.
//
//  Colours are semantic, not decorative: `Brand.success` means "this went
//  right" everywhere it appears, and is never reused because green looked nice.
//

import SwiftUI

// MARK: - Palette

/// The app's colours. Surfaces deliberately use the system's semantic colours
/// so dark mode works without a second palette; only the accents are ours.
enum Brand {

    // Accents — ours, fixed in both appearances.

    /// Primary actions, selection, anything the rider should tap next.
    static let primary = Color(hex: 0x5B4BE1)
    /// The darker end of the primary gradient. Light falls from above, so the
    /// deeper tone sits at the bottom.
    static let primaryDeep = Color(hex: 0x3A2BB8)
    /// Reserved for the brand mark and the one "this is a taxi" flourish.
    static let accent = Color(hex: 0xFFC53D)

    static let success = Color(hex: 0x12B76A)
    static let danger = Color(hex: 0xF04438)
    static let info = Color(hex: 0x2E90FA)

    // Surfaces — system semantic, so they invert correctly in dark mode.

    /// The page behind everything.
    static let canvas = Color(.systemBackground)
    /// A card resting on the canvas.
    static let surface = Color(.secondarySystemBackground)
    /// A control resting on a card.
    static let raised = Color(.tertiarySystemBackground)

    /// The primary gradient, used on exactly one button per screen.
    static let primaryGradient = LinearGradient(
        colors: [primary, primaryDeep],
        startPoint: .top,
        endPoint: .bottom
    )
}

extension Color {
    /// Builds a colour from a hex literal, e.g. `Color(hex: 0x5B4BE1)`.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

// MARK: - Metrics

/// Spacing is a 4-point scale. Every gap in the app is one of these, which is
/// why the layouts feel even without anyone measuring them.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

/// Two radii, and only two: cards and controls share `card`, pills are `pill`.
/// Mixed radii on sibling elements is the most common tell of an unconsidered
/// interface.
enum Radius {
    static let card: CGFloat = 16
    static let control: CGFloat = 14
    static let pill: CGFloat = 999
}

// MARK: - Ride classes

extension RideKind {
    /// Each product gets its own hue, used on its icon, its selected row and
    /// its chip. The colour is a label, so it has to be the same everywhere the
    /// product appears.
    ///
    /// This lives here rather than in `Models.swift` on purpose: that file
    /// imports only Foundation and CoreLocation, which is what lets the tests
    /// run without a UI framework. A `Color` property there would end that.
    var tint: Color {
        switch self {
        case .share:  Color(hex: 0x12B76A)   // green: the thrifty one
        case .single: Brand.primary          // the default, so the brand colour
        case .xl:     Color(hex: 0xF79009)   // amber: bigger, warmer
        }
    }
}

// MARK: - Button styles

/// The one filled, gradient button on a screen. There should never be two.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.l)
            .background {
                RoundedRectangle(cornerRadius: Radius.control)
                    .fill(isEnabled ? AnyShapeStyle(Brand.primaryGradient)
                                    : AnyShapeStyle(Color(.systemGray4)))
            }
            // Two low-opacity layers read as real depth; one hard shadow reads
            // as a glow. The shadow is dropped when disabled so the button
            // visibly stops being liftable.
            .shadow(color: Brand.primary.opacity(isEnabled ? 0.28 : 0), radius: 12, y: 6)
            .shadow(color: Brand.primary.opacity(isEnabled ? 0.16 : 0), radius: 3, y: 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A tinted, unfilled action that sits beside the primary one without
/// competing with it.
struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var tint: Color = Brand.primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? tint : Color(.systemGray))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.l)
            .background {
                RoundedRectangle(cornerRadius: Radius.control)
                    .fill(tint.opacity(isEnabled ? 0.12 : 0.06))
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A small, rounded, tappable label — quick destinations, rider counts, filters.
struct ChipButton: ButtonStyle {
    var tint: Color = Brand.primary
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(filled ? .white : tint)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s + 2)
            .background {
                Capsule().fill(filled ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.12)))
            }
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Surfaces

private struct Card: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: Radius.card)
                    .fill(Brand.surface)
            }
            .overlay {
                // A hairline, not a border. It separates the card from the
                // canvas in dark mode, where the fill alone is nearly invisible.
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            }
    }
}

extension View {
    /// Wraps content in the app's standard card surface.
    func card(padding: CGFloat = Space.l) -> some View {
        modifier(Card(padding: padding))
    }

    /// A coloured circular badge behind an SF Symbol. Used wherever an icon
    /// needs to carry the meaning of its colour.
    func iconBadge(_ tint: Color, size: CGFloat = 40) -> some View {
        self
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(tint.opacity(0.14)))
    }
}
