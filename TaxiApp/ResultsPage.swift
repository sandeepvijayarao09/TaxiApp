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
                loading

            case .failed(let message):
                ContentUnavailableView {
                    Label("No route", systemImage: "map")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(SecondaryButton())
                        .frame(maxWidth: 200)
                }

            case .ready(let trip, let options):
                results(trip: trip, options: options)
            }
        }
        .background(Brand.canvas)
        .navigationTitle(booking.destination.isEmpty ? "Rides" : "To \(booking.destination)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var loading: some View {
        VStack(spacing: Space.l) {
            ProgressView().controlSize(.large).tint(Brand.primary)
            Text("Measuring your route…")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                map(trip)
                tripSummary(trip)
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.m)
            }

            ScrollView {
                VStack(spacing: Space.m) {
                    ForEach(options) { option in
                        optionRow(option)
                    }
                }
                .padding(Space.l)
            }
        }
        .safeAreaInset(edge: .bottom) { footer }
    }

    private func map(_ trip: Trip) -> some View {
        Map {
            Marker(booking.start, coordinate: trip.start).tint(Brand.success)
            Marker(booking.destination, coordinate: trip.end).tint(Brand.danger)
            if !trip.shape.isEmpty {
                MapPolyline(coordinates: trip.shape)
                    .stroke(Brand.primary, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: 260)
    }

    /// Distance and duration float over the map rather than sitting under it:
    /// they describe the map, so they belong on it.
    private func tripSummary(_ trip: Trip) -> some View {
        HStack(spacing: Space.l) {
            // `specifier:` is a Text interpolation and this is a plain String,
            // so the formatting is done here instead.
            summaryStat("point.topleft.down.to.point.bottomright.curvepath.fill",
                        String(format: "%.1f km", trip.kilometres),
                        Brand.primary)
            Divider().frame(height: 28)
            summaryStat("clock.fill", "\(Int(trip.minutes)) min", Brand.info)
            Divider().frame(height: 28)
            summaryStat("person.2.fill", "\(booking.riders)", Brand.accent)
        }
        .padding(.vertical, Space.m)
        .padding(.horizontal, Space.l)
        .background {
            Capsule().fill(.regularMaterial)
        }
        .overlay {
            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private func summaryStat(_ icon: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
    }

    /// One selectable product. The whole card is the control — a row that only
    /// responds on a small radio button is a row people miss.
    private func optionRow(_ option: RideOption) -> some View {
        let selected = booking.selected == option
        let tint = option.kind.tint

        return Button {
            booking.selected = option
        } label: {
            HStack(spacing: Space.l) {
                Image(systemName: option.icon)
                    .iconBadge(tint, size: 48)

                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(option.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    HStack(spacing: Space.s) {
                        Label("\(option.seats)", systemImage: "person.fill")
                        Text("·")
                        Text("\(option.pickupMinutes) min away")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: Space.s)

                VStack(alignment: .trailing, spacing: Space.xs) {
                    Text(option.price, format: .currency(code: "USD"))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    if selected {
                        Label("Selected", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(tint)
                    }
                }
            }
            .padding(Space.l)
            .background {
                RoundedRectangle(cornerRadius: Radius.card)
                    .fill(selected ? tint.opacity(0.10) : Brand.surface)
            }
            .overlay {
                // The selected card is named by a ring in its own colour. Two
                // signals, not one: fill and border, so it survives a squint.
                RoundedRectangle(cornerRadius: Radius.card)
                    .strokeBorder(selected ? tint : Color.primary.opacity(0.06),
                                  lineWidth: selected ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
    }

    // MARK: Footer

    private var footer: some View {
        @Bindable var booking = booking

        return VStack(spacing: Space.m) {
            Picker("Payment", selection: $booking.payment) {
                ForEach(PaymentMethod.allCases) { method in
                    Text(method.rawValue).tag(method)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: Space.m) {
                // "Schedule" from the spec: flips this booking to a later pickup
                // without leaving the screen.
                Button {
                    booking.scheduleLater = true
                    path.append(.confirmation)
                } label: {
                    Label("Schedule", systemImage: "calendar")
                }
                .buttonStyle(SecondaryButton())
                .disabled(booking.selected == nil)
                .frame(maxWidth: 150)

                Button(booking.selected.map { "Select \($0.name)" } ?? "Choose a ride") {
                    path.append(.confirmation)
                }
                .buttonStyle(PrimaryButton())
                .disabled(booking.selected == nil)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .background(.bar)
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
