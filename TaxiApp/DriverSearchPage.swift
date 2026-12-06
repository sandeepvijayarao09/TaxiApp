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
    @Environment(Session.self) private var session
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
        VStack(spacing: 28) {
            Spacer()
            switch phase {
            case .searching: searching
            case .noCars:    message("No cars free", "Every \(booking.selected?.name ?? "car") nearby is on a ride.")
            case .failed(let reason): message("Couldn't reach dispatch", reason)
            }
            Spacer()
            Button("Cancel", role: .destructive) { path.removeAll() }
        }
        .padding()
        .navigationTitle("Finding a driver")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .task { await findDriver() }
        .onAppear { pulse = true }
    }

    // MARK: Phases

    private var searching: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.15))
                    .frame(width: 160, height: 160)
                    .scaleEffect(pulse ? 1.15 : 0.9)
                    .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: pulse)
                Image(systemName: booking.selected?.icon ?? "car.fill")
                    .font(.system(size: 52))
            }

            Text("Finding your \(booking.selected?.name ?? "ride")…")
                .font(.title3.bold())

            if let availability = booking.availability {
                HStack(spacing: 0) {
                    stat("\(availability.nearby)", "nearby")
                    Divider().frame(height: 40)
                    stat("\(availability.free)", "free now")
                    Divider().frame(height: 40)
                    stat(availability.nearestMetres.map { "\(Int($0)) m" } ?? "—", "closest")
                }
                .padding(.vertical, 12)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .transition(.opacity)
            } else {
                ProgressView().padding(.vertical, 24)
            }
        }
        .animation(.default, value: booking.availability)
    }

    private func message(_ title: String, _ detail: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "car.circle")
        } description: {
            Text(detail)
        } actions: {
            Button("Try again") { Task { await findDriver() } }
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

            // Two calls, and the order is the point. The server prices the
            // journey and signs the price; only then is there something to
            // book. The app's own `option.price` was always an estimate — it
            // just used to be the estimate the rider was charged.
            let quoted = try await service.quote(
                QuoteRequest(
                    pickup: ServerCoordinate(trip.start),
                    dropoff: ServerCoordinate(trip.end),
                    metres: trip.meters,
                    seconds: trip.seconds,
                    vehicleClass: option.kind.rawValue,
                    riders: booking.riders
                )
            )
            booking.quotedFareCents = quoted.fareCents

            let view = try await service.createRide(
                CreateRide(
                    pickup: ServerCoordinate(trip.start),
                    dropoff: ServerCoordinate(trip.end),
                    pickupName: booking.start,
                    dropoffName: booking.destination,
                    quote: quoted.quote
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

        } catch let error as RideServiceError where error.isUnauthorized {
            // The stored token has expired or is signed by a key this server
            // no longer has. Showing "unauthorized" on a dispatch screen asks
            // the rider to solve a problem they cannot see; sending them to
            // the login screen asks them to solve the one they can.
            session.signOut()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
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
    .environment(Session(token: "preview-token"))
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
    .environment(Session(token: "preview-token"))
}
