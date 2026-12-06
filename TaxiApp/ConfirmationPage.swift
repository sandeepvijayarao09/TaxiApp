//
//  ConfirmationPage.swift
//  TaxiApp
//
//  The big tick. Confirms what was booked before any driver is involved.
//

import SwiftUI

struct ConfirmationPage: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    /// Drives the tick's entrance. Set in `onAppear` so the animation runs once.
    @State private var shown = false

    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                tick
                    .padding(.top, Space.xl)

                VStack(spacing: Space.s) {
                    Text(booking.scheduleLater ? "Ride scheduled" : "Ride confirmed")
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.3)
                    Text(booking.scheduleLater
                         ? "We'll find you a car closer to the time."
                         : "Your fare is locked in at this price.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                summary
            }
            .padding(Space.l)
        }
        .background(Brand.canvas)
        .safeAreaInset(edge: .bottom) { actions }
        .navigationTitle("Confirmed")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { shown = true }
    }

    // MARK: Tick

    /// Concentric rings behind the mark, each scaling a little further. One
    /// flat tick reads as a status icon; the rings make it read as an event.
    private var tick: some View {
        ZStack {
            Circle()
                .fill(Brand.success.opacity(0.10))
                .frame(width: 180, height: 180)
                .scaleEffect(shown ? 1 : 0.6)

            Circle()
                .fill(Brand.success.opacity(0.16))
                .frame(width: 132, height: 132)
                .scaleEffect(shown ? 1 : 0.6)

            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .foregroundStyle(.white, Brand.success)
                .scaleEffect(shown ? 1 : 0.5)
                .opacity(shown ? 1 : 0)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.6), value: shown)
    }

    // MARK: Summary

    private var summary: some View {
        VStack(spacing: 0) {
            if let option = booking.selected {
                HStack(spacing: Space.m) {
                    Image(systemName: option.icon)
                        .iconBadge(option.kind.tint, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.name).font(.headline)
                        Text("\(option.seats) seats").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(option.price, format: .currency(code: "USD"))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(option.kind.tint)
                }
                .padding(.bottom, Space.l)

                Divider()
                    .padding(.bottom, Space.l)
            }

            VStack(spacing: Space.m) {
                row("Riders", "\(booking.riders)", "person.2.fill", Brand.primary)
                row("Payment", booking.payment.rawValue, "creditcard.fill", Brand.info)
                if booking.scheduleLater {
                    row("Pickup",
                        booking.pickupTime.formatted(date: .abbreviated, time: .shortened),
                        "calendar", Brand.accent)
                }
                if let eta = booking.dropoffETA {
                    row("Arrive", eta.formatted(date: .omitted, time: .shortened),
                        "flag.checkered", Brand.success)
                }
            }
        }
        .card(padding: Space.l)
    }

    private func row(_ label: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(tint)
                .frame(width: 20)
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
        }
        .font(.subheadline)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: Space.m) {
            Button(booking.scheduleLater ? "Find a driver now" : "Find my driver") {
                path.append(.driverSearch)
            }
            .buttonStyle(PrimaryButton())

            // A confirmation screen with no way back is a trap. This unwinds one
            // step to the ride list rather than cancelling the whole booking.
            // The guard matters: `removeLast` on an empty path traps, and the
            // preview renders this view at the root of its stack.
            Button("Change ride") {
                if !path.isEmpty { path.removeLast() }
            }
            .buttonStyle(SecondaryButton(tint: Color(.systemGray)))
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .background(.bar)
    }
}

#Preview {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.destination = "SJC Airport"
    booking.trip = .sample
    booking.selected = RideOption.all(for: .sample).first
    return NavigationStack { ConfirmationPage(path: $path) }
        .environment(booking)
}
