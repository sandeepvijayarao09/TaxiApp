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
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
                .foregroundStyle(.green)
                .scaleEffect(shown ? 1 : 0.5)
                .opacity(shown ? 1 : 0)
                .animation(.spring(response: 0.45, dampingFraction: 0.6), value: shown)

            Text(booking.scheduleLater ? "Ride scheduled" : "Ride confirmed")
                .font(.title.bold())

            summary

            Spacer()

            Button {
                path.append(.driverSearch)
            } label: {
                Text(booking.scheduleLater ? "Find a driver now" : "Find my driver")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.black)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding()
        .navigationTitle("Confirmed")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { shown = true }
    }

    private var summary: some View {
        VStack(spacing: 10) {
            row("Ride", booking.selected?.name ?? "—")
            row("Riders", "\(booking.riders)")
            row("Payment", booking.payment.rawValue)
            if let price = booking.selected?.price {
                row("Fare", price.formatted(.currency(code: "USD")))
            }
            if booking.scheduleLater {
                row("Pickup", booking.pickupTime.formatted(date: .abbreviated, time: .shortened))
            }
            if let eta = booking.dropoffETA {
                row("Arrive", eta.formatted(date: .omitted, time: .shortened))
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).bold()
        }
        .font(.subheadline)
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
