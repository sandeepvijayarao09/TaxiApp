//
//  ResultsPage.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI
import MapKit

/// Shows the measured route and the rides available on it.
///
/// This is the first screen that touches the network. The distance, the duration
/// and the drawn route all come from `MKDirections`; the prices are computed from
/// them. Nothing here is hardcoded except the fare constants.
struct ResultsPage: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    /// Swapped for ``StubTripPlanner`` in previews and tests.
    var planner: TripPlanner = MapKitTripPlanner()

    private enum Phase {
        case loading
        case ready(Trip, [RideOption])
        case failed(String)
    }

    @State private var phase: Phase = .loading

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView("Finding a route…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .failed(let message):
                ContentUnavailableView {
                    Label("No route", systemImage: "map")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }

            case .ready(let trip, let options):
                results(trip: trip, options: options)
            }
        }
        .navigationTitle(booking.destination.isEmpty ? "Rides" : "To \(booking.destination)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    /// Asks the planner for a route, then prices every product against it.
    /// Never throws: a failure becomes a message on screen with a retry.
    private func load() async {
        phase = .loading
        do {
            let trip = try await planner.plan(from: booking.start, to: booking.destination)
            booking.trip = trip
            phase = .ready(trip, RideOption.all(for: trip))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: Loaded state

    @ViewBuilder
    private func results(trip: Trip, options: [RideOption]) -> some View {
        @Bindable var booking = booking

        VStack(spacing: 0) {
            Map {
                Marker(booking.start, coordinate: trip.start).tint(.green)
                Marker(booking.destination, coordinate: trip.end).tint(.red)
                if !trip.shape.isEmpty {
                    MapPolyline(coordinates: trip.shape)
                        .stroke(.blue, lineWidth: 5)
                }
            }
            .frame(height: 240)

            Text("\(trip.kilometres, specifier: "%.1f") km · \(Int(trip.minutes)) min drive")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)

            List(options, selection: $booking.selected) { option in
                HStack(spacing: 12) {
                    Image(systemName: option.icon)
                        .frame(width: 30)
                    VStack(alignment: .leading) {
                        Text(option.name).font(.headline)
                        Text("\(option.seats) seats · \(option.pickupMinutes) min away")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(option.price, format: .currency(code: "USD")).bold()
                }
                .contentShape(.rect)
                .tag(option)
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))

            footer
        }
    }

    private var footer: some View {
        @Bindable var booking = booking

        return VStack(spacing: 12) {
            Picker("Payment", selection: $booking.payment) {
                ForEach(PaymentMethod.allCases) { method in
                    Text(method.rawValue).tag(method)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                // "Schedule" from the spec: flips this booking to a later pickup
                // without leaving the screen.
                Button {
                    booking.scheduleLater = true
                    path.append(.confirmation)
                } label: {
                    Label("Schedule", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color(.systemGray5))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .foregroundStyle(.primary)
                .disabled(booking.selected == nil)

                Button {
                    path.append(.confirmation)
                } label: {
                    Text(booking.selected.map { "Select \($0.name)" } ?? "Choose a ride")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(booking.selected == nil ? Color.gray : Color.black)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .disabled(booking.selected == nil)
            }
        }
        .padding()
    }
}

#Preview("Loaded") {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.destination = "SJC Airport"
    return NavigationStack {
        ResultsPage(path: $path, planner: StubTripPlanner())
    }
    .environment(booking)
}

#Preview("No route") {
    @Previewable @State var path: [Route] = []
    let booking = Booking()
    booking.destination = "Atlantis"
    return NavigationStack {
        ResultsPage(path: $path, planner: StubTripPlanner(failure: .placeNotFound("Atlantis")))
    }
    .environment(booking)
}
