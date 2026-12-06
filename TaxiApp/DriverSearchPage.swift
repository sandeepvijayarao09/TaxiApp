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
        /// The ride exists and is in the queue; every car is busy.
        case waiting
        /// The ride exists and is for later. Nothing is wrong.
        case booked(Date)
        case failed(String)
    }

    @State private var phase: Phase = .searching
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            switch phase {
            case .searching: searching
            case .waiting:   waiting
            case .booked(let when): booked(for: when)
            case .failed(let reason): message("Couldn't reach dispatch", reason) { Task { await findDriver() } }
            }
            Spacer()
            Button("Cancel", role: .destructive) { path.removeAll() }
        }
        .padding()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .task { await findDriver() }
        .onAppear { pulse = true }
    }

    /// The title follows the phase. Leaving "Finding a driver" above a ride
    /// booked for Tuesday says the app is doing something it is not.
    private var title: String {
        switch phase {
        case .searching, .failed: "Finding a driver"
        case .waiting:            "In the queue"
        case .booked:             "Booked"
        }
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

    /// Every car is busy. The ride is already booked and in the queue, so
    /// there is deliberately no Try again here: tapping it used to post a
    /// second ride and abandon the first.
    private var waiting: some View {
        ContentUnavailableView {
            Label("Waiting for a car", systemImage: "clock.badge.checkmark")
        } description: {
            Text("Every \(booking.selected?.name ?? "car") nearby is on a ride. "
                 + "You are in the queue and will be matched as soon as one is free.")
        }
    }

    /// Booked for later. The server holds it, unmatched, until it is due.
    private func booked(for when: Date) -> some View {
        ContentUnavailableView {
            Label("Booked for later", systemImage: "calendar.badge.checkmark")
        } description: {
            Text("A car will be assigned at \(when.formatted(date: .abbreviated, time: .shortened)).")
        } actions: {
            Button("Done") { path.removeAll() }
        }
    }

    private func message(_ title: String, _ detail: String,
                         retry: @escaping () -> Void) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "car.circle")
        } description: {
            Text(detail)
        } actions: {
            Button("Try again", action: retry)
        }
    }

    // MARK: Work

    /// Reads availability, then requests the ride.
    ///
    /// A ride that comes back with no driver means one of two different
    /// things, and saying the wrong one is a lie: either it is booked for
    /// later and nothing is meant to happen yet, or every car is busy and the
    /// dispatcher will match it the moment one frees.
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
                    quote: quoted.quote,
                    // Only when the rider actually chose a later time. A
                    // scheduled ride is held unmatched by the server until it
                    // is due, so sending today's date by accident would park
                    // the booking indefinitely.
                    scheduledFor: booking.scheduleLater ? booking.pickupTime : nil
                )
            )

            booking.serverRideID = view.ride.id
            booking.serverState = view.ride.state
            booking.serverDriver = view.driver

            guard view.driver != nil else {
                if let when = view.ride.scheduledFor {
                    phase = .booked(when)
                } else {
                    phase = .waiting
                    await waitForACar()
                }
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

    /// Re-reads the ride until the dispatcher finds it a car.
    ///
    /// The same polling the next screen does, for the same reason: the server
    /// pushes nothing. It stops as soon as there is a driver, and on a ride
    /// that has been cancelled, so a rider who backs out does not leave a loop
    /// running.
    private func waitForACar() async {
        guard let rideID = booking.serverRideID else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            guard let view = try? await service.ride(id: rideID) else { continue }
            booking.serverState = view.ride.state
            if let driver = view.driver {
                booking.serverDriver = driver
                path.append(.driverComing)
                return
            }
            if view.ride.state == .cancelled { return }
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
