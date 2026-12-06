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
    @State private var totalSeconds = 0
    @State private var confirmingEnd = false

    private var steps: [RouteStep] { booking.trip?.steps ?? [] }

    /// How far along the journey is, 0 to 1. Guarded because a zero-length trip
    /// would divide by zero on the first frame.
    private var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(totalSeconds - secondsRemaining) / Double(totalSeconds)
    }

    var body: some View {
        VStack(spacing: 0) {
            map
            nextTurn
            footer
        }
        .background(Brand.canvas)
        .navigationTitle("On the way")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .task { await drive() }
    }

    @ViewBuilder
    private var map: some View {
        if let trip = booking.trip {
            Map {
                Marker("You", coordinate: trip.start).tint(Brand.primary)
                Marker(booking.destination, coordinate: trip.end).tint(Brand.danger)
                if !trip.shape.isEmpty {
                    MapPolyline(coordinates: trip.shape)
                        .stroke(Brand.primary, style: .init(lineWidth: 7, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            Color(.systemGray5)
        }
    }

    /// The navigation banner. Green, because it is the one instruction the
    /// rider is meant to act on, and nothing else on this screen is green.
    private var nextTurn: some View {
        let arriving = !steps.indices.contains(stepIndex)

        return HStack(spacing: Space.l) {
            Image(systemName: arriving ? "flag.checkered" : "arrow.turn.up.right")
                .iconBadge(arriving ? Brand.success : Brand.primary, size: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(arriving ? "Arriving" : "Next turn")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text(arriving ? "You're nearly there" : steps[stepIndex].instruction)
                    .font(.headline)
                    .lineLimit(2)
            }

            Spacer(minLength: Space.s)

            if !arriving {
                Text("\(Int(steps[stepIndex].meters)) m")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(Brand.primary)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                    .background(Capsule().fill(Brand.primary.opacity(0.12)))
            }
        }
        .padding(Space.l)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: stepIndex)
    }

    private var footer: some View {
        VStack(spacing: Space.m) {
            progressBar

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(arrivalText)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(secondsRemaining > 0 ? .primary : Brand.success)
                    Text("to \(booking.destination)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("End ride") { confirmingEnd = true }
                    .buttonStyle(SecondaryButton(tint: Brand.danger))
                    .frame(maxWidth: 130)
                    // Anchored to the button for the same reason as the
                    // cancel dialog on the previous screen.
                    .confirmationDialog("End this ride?",
                                        isPresented: $confirmingEnd,
                                        titleVisibility: .visible) {
                        Button("End ride", role: .destructive) { Task { await endRide() } }
                        Button("Stay in the car", role: .cancel) {}
                    }
            }
        }
        .padding(Space.l)
    }

    /// A thin capsule rather than a `ProgressView`, so it can carry the brand
    /// gradient and animate smoothly as the countdown ticks.
    private var progressBar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.systemGray5))
                Capsule()
                    .fill(Brand.primaryGradient)
                    .frame(width: max(6, geometry.size.width * progress))
            }
        }
        .frame(height: 6)
        .animation(.easeInOut(duration: 0.6), value: progress)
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
        totalSeconds = secondsRemaining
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
