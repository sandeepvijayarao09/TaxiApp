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
//  The interface is monochrome. Colour appears in exactly two places, and in
//  both of them it is information rather than decoration: a destructive action
//  and a confirmed one. Nothing else is tinted, so nothing competes with the
//  map, which is the only genuinely colourful thing on screen and the thing
//  the rider is actually reading.
//

import SwiftUI

// MARK: - Palette

enum Brand {

    // Ink. `primary` is the label colour, so it inverts with the appearance:
    // a filled button is black-on-white in light mode and white-on-black in
    // dark, with no second palette to maintain.

    /// Primary actions, selection, anything the rider should tap next.
    static let primary = Color(.label)
    /// The far end of the primary gradient. Equal to `primary` while the app
    /// is monochrome; kept as a separate role so a tonal fill is one edit away.
    static let primaryDeep = Color(.label)
    /// What sits *on* a primary fill. Never `.white` at the call site: on an
    /// inverting fill a fixed white is invisible in one of the two appearances.
    static let onPrimary = Color(.systemBackground)

    /// Supporting marks — icons and values that label something without
    /// claiming attention.
    static let accent = Color(.secondaryLabel)
    static let info = Color(.secondaryLabel)

    // The two survivors. These are the system's own semantic colours, not a
    // brand's: red means destructive on every iOS screen the rider has used,
    // and dropping it to grey would cost real meaning to save no clutter.

    static let success = Color(.systemGreen)
    static let danger = Color(.systemRed)

    // Surfaces — system semantic, so they invert correctly in dark mode.

    /// The page behind everything.
    static let canvas = Color(.systemBackground)
    /// A card resting on the canvas.
    static let surface = Color(.secondarySystemBackground)
    /// A control resting on a card.
    static let raised = Color(.tertiarySystemBackground)

    /// The primary fill, used on exactly one button per screen.
    static let primaryGradient = LinearGradient(
        colors: [primary, primaryDeep],
        startPoint: .top,
        endPoint: .bottom
    )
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
    /// The colour a product carries onto every screen it appears on.
    ///
    /// Monochrome for now: the three products are told apart by their icon,
    /// their name and their price, which is enough, and three hues competing
    /// on one list was the loudest thing in the app. The property stays so
    /// that giving them colour again is one edit rather than seven.
    ///
    /// This lives here rather than in `Models.swift` on purpose: that file
    /// imports only Foundation and CoreLocation, which is what lets the tests
    /// run without a UI framework. A `Color` property there would end that.
    var tint: Color { Brand.primary }
}

// MARK: - Button styles

/// The one filled button on a screen. There should never be two.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? Brand.onPrimary : Color(.systemGray))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.l)
            .background {
                RoundedRectangle(cornerRadius: Radius.control)
                    .fill(isEnabled ? AnyShapeStyle(Brand.primaryGradient)
                                    : AnyShapeStyle(Color(.systemGray5)))
            }
            // Two low-opacity layers read as real depth; one hard shadow reads
            // as a glow. Black rather than the fill colour: a shadow tinted
            // with an inverting ink becomes a white halo in dark mode.
            .shadow(color: .black.opacity(isEnabled ? 0.20 : 0), radius: 12, y: 6)
            .shadow(color: .black.opacity(isEnabled ? 0.12 : 0), radius: 3, y: 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// An unfilled action that sits beside the primary one without competing
/// with it.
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
                    .fill(Color(.secondarySystemFill).opacity(isEnabled ? 1 : 0.5))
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
            .foregroundStyle(filled ? Brand.onPrimary : tint)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s + 2)
            .background {
                Capsule().fill(filled ? AnyShapeStyle(tint)
                                      : AnyShapeStyle(Color(.secondarySystemFill)))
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

    /// A circular badge behind an SF Symbol, filled with a wash of the symbol's
    /// own colour so the two always agree.
    func iconBadge(_ tint: Color, size: CGFloat = 40) -> some View {
        self
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(tint.opacity(0.12)))
    }
}
