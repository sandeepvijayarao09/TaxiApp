//
//  RidePage.swift
//  TaxiApp
//
//  The ride itself: the route on a map, a countdown to arrival, and the next
//  turn. The turn instructions are real — they come from `MKRoute.steps`, which
//  the planner copied into ``Trip/steps``.
//

import SwiftUI
import MapKit

struct RidePage: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    /// How long each instruction stays on screen. Real navigation advances on
    /// position; with no location updates this app advances on a timer.
    var stepInterval: Duration = .seconds(4)

    var service: RideService = HTTPRideService()

    @State private var stepIndex = 0
    @State private var secondsRemaining = 0

    private var steps: [RouteStep] { booking.trip?.steps ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            map
            nextTurn
            footer
        }
        .navigationTitle("On the way")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .task { await drive() }
    }

    @ViewBuilder
    private var map: some View {
        if let trip = booking.trip {
            Map {
                Marker("You", coordinate: trip.start).tint(.blue)
                Marker(booking.destination, coordinate: trip.end).tint(.red)
                if !trip.shape.isEmpty {
                    MapPolyline(coordinates: trip.shape).stroke(.blue, lineWidth: 6)
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            Color(.systemGray5)
        }
    }

    private var nextTurn: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.turn.up.right")
                .font(.title2)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("Next turn").font(.caption2).foregroundStyle(.secondary)
                Text(steps.indices.contains(stepIndex) ? steps[stepIndex].instruction : "Arriving")
                    .font(.headline)
                    .lineLimit(2)
            }
            Spacer()
            if steps.indices.contains(stepIndex) {
                Text("\(Int(steps[stepIndex].meters)) m")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
    }

    private var footer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(arrivalText).font(.title3.bold()).monospacedDigit()
                Text("to \(booking.destination)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("End ride", role: .destructive) {
                Task { await endRide() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private var arrivalText: String {
        guard secondsRemaining > 0 else { return "Arrived" }
        let minutes = secondsRemaining / 60
        let seconds = secondsRemaining % 60
        return minutes > 0 ? "\(minutes) min \(seconds)s left" : "\(seconds)s left"
    }

    /// Tells the server the ride finished, then clears the booking.
    ///
    /// The ride is cleared locally whether or not the call succeeds: the rider is
    /// out of the car either way, and stranding them on this screen because
    /// dispatch is unreachable would be the worse failure. The server reconciles
    /// an unfinished ride on its own.
    private func endRide() async {
        if let rideID = booking.serverRideID {
            _ = try? await service.send(event: "completed", rideID: rideID)
        }
        booking.reset()
        path.removeAll()
    }

    /// Counts the journey down and advances the instruction banner.
    ///
    /// Time is compressed: one real second stands for one minute of the journey,
    /// so the demo finishes rather than running for a quarter of an hour.
    private func drive() async {
        secondsRemaining = Int(booking.trip?.seconds ?? 0)
        let tick = Duration.seconds(1)
        var sinceStep = Duration.zero

        while secondsRemaining > 0 {
            try? await Task.sleep(for: tick)
            if Task.isCancelled { return }
            secondsRemaining = max(0, secondsRemaining - 60)
            sinceStep += tick
            if sinceStep >= stepInterval, stepIndex < steps.count - 1 {
                stepIndex += 1
                sinceStep = .zero
            }
        }
    }
}

#Preview {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.destination = "SJC Airport"
    booking.trip = .sample
    booking.selected = RideOption.all(for: .sample)[1]
    return NavigationStack { RidePage(path: $path, service: StubRideService()) }
        .environment(booking)
}
