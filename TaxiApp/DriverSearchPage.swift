//
//  DriverSearchPage.swift
//  TaxiApp
//
//  Asks the dispatch server for a car.
//
//  Two calls, in order: `GET /v1/drivers/nearby` so the rider sees real counts
//  while they wait, then `POST /v1/rides`, which creates the ride and matches
//  the nearest free driver in one step. The driver that comes back is the
//  server's decision — this screen does not choose one.
//

import SwiftUI

struct DriverSearchPage: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    /// Swapped for ``StubRideService`` in previews and tests.
    var service: RideService = HTTPRideService()

    private enum Phase {
        case searching
        case noCars
        case failed(String)
    }

    @State private var phase: Phase = .searching
    @State private var pulse = false

    var body: some View {
        VStack(spacing: Space.xl) {
            Spacer()
            switch phase {
            case .searching: searching
            case .noCars:    message("No cars free", "Every \(booking.selected?.name ?? "car") nearby is on a ride.")
            case .failed(let reason): message("Couldn't reach dispatch", reason)
            }
            Spacer()

            Button("Cancel search") { path.removeAll() }
                .buttonStyle(SecondaryButton(tint: Brand.danger))
        }
        .padding(Space.l)
        .background(Brand.canvas)
        .navigationTitle("Finding a driver")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .task { await findDriver() }
        .onAppear { pulse = true }
    }

    // MARK: Phases

    private var searching: some View {
        let tint = booking.selected?.kind.tint ?? Brand.primary

        return VStack(spacing: Space.xl) {
            radar(tint)

            VStack(spacing: Space.s) {
                Text("Finding your \(booking.selected?.name ?? "ride")…")
                    .font(.title3.weight(.bold))
                Text("Matching you with the nearest free car")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let availability = booking.availability {
                HStack(spacing: 0) {
                    stat("\(availability.nearby)", "nearby", "car.fill", Brand.primary)
                    Divider().frame(height: 44)
                    stat("\(availability.free)", "free now", "checkmark.circle.fill", Brand.success)
                    Divider().frame(height: 44)
                    stat(availability.nearestMetres.map { "\(Int($0))m" } ?? "—",
                         "closest", "location.fill", Brand.info)
                }
                .padding(.vertical, Space.l)
                .card(padding: 0)
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else {
                ProgressView().tint(tint).padding(.vertical, Space.xl)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: booking.availability)
    }

    /// Three rings pulsing outward in the product's own colour. The staggered
    /// delays are what make it read as a sweep rather than a throb.
    private func radar(_ tint: Color) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .fill(tint.opacity(0.12))
                    .frame(width: 120 + CGFloat(ring) * 44)
                    .scaleEffect(pulse ? 1.08 : 0.88)
                    .animation(
                        .easeInOut(duration: 1.6)
                        .repeatForever(autoreverses: true)
                        .delay(Double(ring) * 0.22),
                        value: pulse
                    )
            }

            Circle()
                .fill(tint)
                .frame(width: 92, height: 92)
                .shadow(color: .black.opacity(0.22), radius: 16, y: 8)

            Image(systemName: booking.selected?.icon ?? "car.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Brand.onPrimary)
        }
        .frame(height: 220)
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: Space.l) {
            Image(systemName: "car.circle.fill")
                .iconBadge(Brand.danger, size: 72)

            VStack(spacing: Space.s) {
                Text(title).font(.title3.weight(.bold))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button("Try again") { Task { await findDriver() } }
                .buttonStyle(PrimaryButton())
                .frame(maxWidth: 240)
        }
    }

    // MARK: Work

    /// Reads availability, then requests the ride. A ride that comes back still
    /// `requested` means the server found nobody free.
    private func findDriver() async {
        guard let option = booking.selected, let trip = booking.trip else {
            phase = .failed("No ride selected.")
            return
        }
        phase = .searching

        do {
            booking.availability = try await service.availability(
                near: trip.start,
                vehicleClass: option.kind.rawValue
            )

            let view = try await service.createRide(
                CreateRide(
                    pickup: ServerCoordinate(trip.start),
                    dropoff: ServerCoordinate(trip.end),
                    pickupName: booking.start,
                    dropoffName: booking.destination,
                    vehicleClass: option.kind.rawValue,
                    riders: booking.riders,
                    fareCents: Int((option.price * 100).rounded())
                )
            )

            booking.serverRideID = view.ride.id
            booking.serverState = view.ride.state
            booking.serverDriver = view.driver

            guard view.driver != nil else {
                phase = .noCars
                return
            }
            path.append(.driverComing)

        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func stat(_ value: String, _ label: String, _ icon: String, _ tint: Color) -> some View {
        VStack(spacing: Space.xs) {
            Image(systemName: icon)
                .font(.caption2.bold())
                .foregroundStyle(tint)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Searching") {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.trip = .sample
    booking.selected = RideOption.all(for: .sample).first
    return NavigationStack {
        DriverSearchPage(path: $path, service: StubRideService())
    }
    .environment(booking)
}

#Preview("Server down") {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.trip = .sample
    booking.selected = RideOption.all(for: .sample).first
    return NavigationStack {
        DriverSearchPage(path: $path, service: StubRideService(failure: .offline))
    }
    .environment(booking)
}
