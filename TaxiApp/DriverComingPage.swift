//
//  DriverComingPage.swift
//  TaxiApp
//
//  The car has been assigned and is on its way. Shows who is coming, in what,
//  when they will arrive (ETD) and when the rider will get there (ETA).
//

import SwiftUI
import MapKit

struct DriverComingPage: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    var service: RideService = HTTPRideService()

    @State private var busy = false
    @State private var cancelling = false
    @State private var confirmingCancel = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            map
            details
        }
        .navigationTitle("Driver on the way")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .task { await followTheCar() }
    }

    @ViewBuilder
    private var map: some View {
        if let trip = booking.trip {
            Map {
                Marker("Pickup", coordinate: trip.start).tint(.green)
                Marker(booking.destination, coordinate: trip.end).tint(.red)
                if !trip.shape.isEmpty {
                    MapPolyline(coordinates: trip.shape).stroke(.blue, lineWidth: 5)
                }
                // The car. Its position comes from the server, which walks it
                // towards the pickup on every dispatcher tick.
                if let driver = booking.serverDriver {
                    Annotation(driver.vehicle, coordinate: driver.location.clLocation) {
                        Image(systemName: "car.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(Circle().fill(.black))
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    }
                }
            }
            .frame(height: 260)
            // Without this the marker jumps between poll results; with it the
            // car slides, which is what two seconds of interpolation buys.
            .animation(.linear(duration: 2), value: booking.serverDriver?.location)
        } else {
            Color(.systemGray5).frame(height: 260)
        }
    }

    private var details: some View {
        VStack(spacing: 16) {
            if let driver = booking.serverDriver {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(driver.name).font(.headline)
                        Text(driver.vehicle).font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                            Text(driver.rating, format: .number.precision(.fractionLength(1)))
                                .font(.caption)
                        }
                    }
                    Spacer()
                    Text(driver.plate)
                        .font(.caption.monospaced().bold())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color(.systemGray5))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }

            Divider()

            HStack(spacing: 0) {
                // ETD here means "expected time of pickup" — when the car reaches
                // the rider. ETA is when the rider reaches the destination.
                stat("ETD", booking.pickupETA?.formatted(date: .omitted, time: .shortened) ?? "—")
                Divider().frame(height: 40)
                stat("ETA", booking.dropoffETA?.formatted(date: .omitted, time: .shortened) ?? "—")
                Divider().frame(height: 40)
                stat("Type", booking.selected?.name ?? "—")
                Divider().frame(height: 40)
                stat("Seats", "\(booking.selected?.seats ?? 0)")
            }

            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Button {
                Task { await startRide() }
            } label: {
                Group {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Text("Driver arrived — start ride")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.black)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(busy || cancelling)

            // The server has always accepted `cancelled` from `matched`;
            // without this nothing in the app can send it, so a whole branch
            // of the state machine is unreachable from the UI.
            Button(role: .destructive) {
                confirmingCancel = true
            } label: {
                Group {
                    if cancelling {
                        ProgressView()
                    } else {
                        Text("Cancel ride")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(busy || cancelling)
            // Anchored to the button rather than the screen: a dialog hung off
            // the root opens at the top of the map, with nothing to connect it
            // to the control that summoned it.
            .confirmationDialog("Cancel this ride?",
                                isPresented: $confirmingCancel,
                                titleVisibility: .visible) {
                Button("Cancel ride", role: .destructive) { Task { await cancelRide() } }
                Button("Keep my ride", role: .cancel) {}
            } message: {
                Text("Your driver is already on the way.")
            }
        }
        .padding()
    }

    /// Re-reads the ride every couple of seconds so the car moves.
    ///
    /// Polling, because this server pushes nothing. A real one holds a
    /// WebSocket open and sends a position when it changes, which is both
    /// cheaper and faster; this is the version you build before you have one,
    /// and it is honest about costing a request per rider per two seconds.
    private func followTheCar() async {
        guard let rideID = booking.serverRideID else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            guard let view = try? await service.ride(id: rideID) else { continue }
            booking.serverDriver = view.driver
            booking.serverState = view.ride.state
        }
    }

    /// Posts the two events the server needs to move `matched` to `inProgress`.
    ///
    /// Two calls rather than one because they are two different facts: the car
    /// reached the rider, and then the rider got in. The server will reject
    /// `started` on a ride it does not believe has arrived.
    private func startRide() async {
        guard let rideID = booking.serverRideID else {
            problem = "This ride was never registered with dispatch."
            return
        }
        busy = true
        problem = nil
        do {
            _ = try await service.send(event: "arrived", rideID: rideID)
            let view = try await service.send(event: "started", rideID: rideID)
            booking.serverState = view.ride.state
            busy = false
            path.append(.ride)
        } catch {
            busy = false
            problem = error.localizedDescription
        }
    }

    /// Tells dispatch the rider is not taking this ride, which releases the
    /// car back into the fleet.
    ///
    /// Unlike ``endRide()`` on the next screen, this one reports its failure
    /// rather than clearing the booking regardless. Ending a ride that the
    /// server missed costs nothing — the rider is out of the car either way.
    /// A cancel that silently did not happen holds a car forever.
    private func cancelRide() async {
        guard let rideID = booking.serverRideID else {
            booking.reset()
            path.removeAll()
            return
        }
        cancelling = true
        problem = nil
        do {
            _ = try await service.send(event: "cancelled", rideID: rideID)
            cancelling = false
            booking.reset()
            path.removeAll()
        } catch {
            cancelling = false
            problem = "Couldn't cancel: \(error.localizedDescription)"
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.bold()).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.destination = "SJC Airport"
    booking.trip = .sample
    booking.selected = RideOption.all(for: .sample)[1]
    booking.serverRideID = "stub-ride"
    booking.serverDriver = ServerDriver(id: "d-003", name: "Tomás Herrera",
                                        vehicle: "Honda Accord", plate: "6QMN503", rating: 4.7,
                                        location: ServerCoordinate(latitude: 37.3301,
                                                                   longitude: -121.9012))
    return NavigationStack { DriverComingPage(path: $path, service: StubRideService()) }
        .environment(booking)
}
