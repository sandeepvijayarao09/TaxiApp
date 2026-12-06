//
//  SearchView.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI

/// Collects the two place names and the rider count. It reads and writes the
/// shared ``Booking``, so the schedule choice made on the home screen is already
/// set when this screen opens.
struct SearchView: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    /// Which field the keyboard is in, so the active row can be highlighted.
    @FocusState private var focused: Field?

    private enum Field { case start, destination }

    var body: some View {
        @Bindable var booking = booking

        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                journeyCard
                whenRow

                if booking.scheduleLater {
                    DatePicker("Pickup time", selection: $booking.pickupTime, in: Date()...)
                        .datePickerStyle(.compact)
                        .tint(Brand.primary)
                        .card()
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                riderRow
            }
            .padding(Space.l)
        }
        .background(Brand.canvas)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: booking.scheduleLater)
        .safeAreaInset(edge: .bottom) { findRidesBar }
        .navigationTitle("Plan your ride")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Journey

    /// Start and destination share one card joined by a rail, because they are
    /// one piece of information — a journey — not two unrelated text fields.
    private var journeyCard: some View {
        @Bindable var booking = booking

        return HStack(spacing: Space.m) {
            rail

            VStack(spacing: 0) {
                field("Pickup from", text: $booking.start, field: .start)
                Divider().padding(.leading, 2)
                field("Where to?", text: $booking.destination, field: .destination)
            }

            swapButton
        }
        .padding(Space.l)
        .background {
            RoundedRectangle(cornerRadius: Radius.card).fill(Brand.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    /// The dot-line-square every rider app uses. Green means where you are,
    /// red means where you are going — the same meanings the map markers use.
    private var rail: some View {
        VStack(spacing: Space.xs) {
            Circle()
                .fill(Brand.success)
                .frame(width: 10, height: 10)
            Rectangle()
                .fill(Color(.systemGray4))
                .frame(width: 2)
                .frame(maxHeight: .infinity)
            RoundedRectangle(cornerRadius: 2)
                .fill(Brand.danger)
                .frame(width: 10, height: 10)
        }
        .padding(.vertical, Space.l)
    }

    private var swapButton: some View {
        Button {
            // The single most-wanted button on this screen and the cheapest to
            // provide: the rider typed both ends, they just typed them the
            // wrong way round.
            swap(&booking.start, &booking.destination)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.subheadline.bold())
                .foregroundStyle(Brand.primary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Brand.primary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .disabled(booking.start.isEmpty && booking.destination.isEmpty)
        .opacity(booking.start.isEmpty && booking.destination.isEmpty ? 0.4 : 1)
        .accessibilityLabel("Swap pickup and destination")
    }

    private func field(_ placeholder: String, text: Binding<String>, field: Field) -> some View {
        HStack(spacing: Space.s) {
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused, equals: field)
                .font(.body.weight(.medium))

            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                    focused = field
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(placeholder)")
            }
        }
        .padding(.vertical, Space.m)
    }

    // MARK: Options

    private var whenRow: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            label("When")
            HStack(spacing: Space.m) {
                Button { booking.scheduleLater = false } label: {
                    Label("Now", systemImage: "bolt.fill")
                }
                .buttonStyle(ChipButton(tint: Brand.success, filled: !booking.scheduleLater))

                Button { booking.scheduleLater = true } label: {
                    Label("Later", systemImage: "clock.fill")
                }
                .buttonStyle(ChipButton(tint: Brand.primary, filled: booking.scheduleLater))

                Spacer()
            }
        }
    }

    /// Rider count as four visible chips rather than a menu: one tap instead of
    /// two, and the current value is readable without opening anything.
    private var riderRow: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            label("Riders")
            HStack(spacing: Space.m) {
                ForEach(1...4, id: \.self) { count in
                    Button {
                        booking.riders = count
                    } label: {
                        Text("\(count)")
                            .frame(minWidth: 18)
                    }
                    .buttonStyle(ChipButton(tint: Brand.primary, filled: booking.riders == count))
                    .accessibilityLabel("\(count) rider\(count > 1 ? "s" : "")")
                }
                Spacer()
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(.secondary)
    }

    // MARK: Action

    /// Pinned to the bottom so the primary action is reachable with a thumb and
    /// never scrolls away.
    private var findRidesBar: some View {
        VStack(spacing: Space.s) {
            Button("Find rides") { path.append(.results) }
                .buttonStyle(PrimaryButton())
                .disabled(!booking.canSearch)

            if !booking.canSearch {
                Text("Enter a pickup and a destination")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .background(.bar)
    }
}

#Preview {
    @Previewable @State var path: [Route] = []
    return NavigationStack { SearchView(path: $path) }
        .environment(Booking())
}
