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
    @State private var problem: String?
    @State private var confirmingCancel = false

    var body: some View {
        VStack(spacing: 0) {
            map
            details
        }
        .background(Brand.canvas)
        .navigationTitle("Driver on the way")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }

    @ViewBuilder
    private var map: some View {
        if let trip = booking.trip {
            Map {
                Marker("Pickup", coordinate: trip.start).tint(Brand.success)
                Marker(booking.destination, coordinate: trip.end).tint(Brand.danger)
                if !trip.shape.isEmpty {
                    MapPolyline(coordinates: trip.shape)
                        .stroke(Brand.primary, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            Color(.systemGray5).frame(maxHeight: .infinity)
        }
    }

    private var details: some View {
        VStack(spacing: Space.l) {
            if let driver = booking.serverDriver {
                driverCard(driver)
            }

            etaRow

            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Brand.danger)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.m)
                    .background {
                        RoundedRectangle(cornerRadius: Radius.control)
                            .fill(Brand.danger.opacity(0.10))
                    }
            }

            VStack(spacing: Space.m) {
                Button {
                    Task { await startRide() }
                } label: {
                    if busy {
                        ProgressView().tint(Brand.onPrimary)
                    } else {
                        Label("Driver arrived — start ride", systemImage: "figure.wave")
                    }
                }
                .buttonStyle(PrimaryButton())
                .disabled(busy || cancelling)

                // The server has always accepted `cancelled` from `matched`;
                // until now nothing in the app could send it, so a whole branch
                // of the state machine was unreachable from the UI.
                Button {
                    confirmingCancel = true
                } label: {
                    if cancelling {
                        ProgressView().tint(Brand.danger)
                    } else {
                        Label("Cancel ride", systemImage: "xmark")
                    }
                }
                .buttonStyle(SecondaryButton(tint: Brand.danger))
                .disabled(busy || cancelling)
                // Anchored to the button, not the screen: a dialog that opens
                // at the top of the map has no visible relationship to the
                // control that summoned it.
                .confirmationDialog("Cancel this ride?",
                                    isPresented: $confirmingCancel,
                                    titleVisibility: .visible) {
                    Button("Cancel ride", role: .destructive) { Task { await cancelRide() } }
                    Button("Keep my ride", role: .cancel) {}
                } message: {
                    Text("Your driver is already on the way.")
                }
            }
        }
        .padding(Space.l)
        .background(Brand.canvas)
    }

    /// Who is coming, in what, and the plate — the three things a rider checks
    /// before getting into a stranger's car, so they get the most emphasis.
    private func driverCard(_ driver: ServerDriver) -> some View {
        HStack(spacing: Space.l) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(Brand.primary.gradient)

                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(.white, Brand.success)
                    .background(Circle().fill(Brand.canvas).frame(width: 16, height: 16))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(driver.name)
                    .font(.headline)
                Text(driver.vehicle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: Space.xs) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Brand.accent)
                    Text(driver.rating, format: .number.precision(.fractionLength(1)))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
            }

            Spacer()

            Text(driver.plate)
                .font(.caption.monospaced().bold())
                .foregroundStyle(.primary)
                .padding(.horizontal, Space.s + 2)
                .padding(.vertical, Space.s)
                .background {
                    RoundedRectangle(cornerRadius: Radius.control - 6)
                        .fill(Brand.accent.opacity(0.22))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.control - 6)
                        .strokeBorder(Brand.accent.opacity(0.5), lineWidth: 1)
                }
        }
        .card()
    }

    private var etaRow: some View {
        HStack(spacing: 0) {
            // ETD here means "expected time of pickup" — when the car reaches
            // the rider. ETA is when the rider reaches the destination.
            stat("ETD", booking.pickupETA?.formatted(date: .omitted, time: .shortened) ?? "—",
                 "car.fill", Brand.primary)
            Divider().frame(height: 40)
            stat("ETA", booking.dropoffETA?.formatted(date: .omitted, time: .shortened) ?? "—",
                 "flag.checkered", Brand.success)
            Divider().frame(height: 40)
            stat("Type", booking.selected?.name ?? "—",
                 booking.selected?.icon ?? "car.fill", booking.selected?.kind.tint ?? Brand.info)
            Divider().frame(height: 40)
            stat("Seats", "\(booking.selected?.seats ?? 0)", "person.2.fill", Brand.accent)
        }
        .padding(.vertical, Space.m)
        .card(padding: 0)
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

    /// Tells dispatch the rider is not taking this ride, which releases the car
    /// back into the fleet. Unlike ending a ride, this one reports its failure:
    /// a cancel that silently did not happen leaves a car held forever.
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

    private func stat(_ label: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption2.bold())
                .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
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
                                        vehicle: "Honda Accord", plate: "6QMN503", rating: 4.7)
    return NavigationStack { DriverComingPage(path: $path, service: StubRideService()) }
        .environment(booking)
}
