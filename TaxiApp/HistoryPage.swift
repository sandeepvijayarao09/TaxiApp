//
//  HistoryPage.swift
//  TaxiApp
//
//  Every ride this account has booked.
//
//  `GET /v1/rides` has existed, authenticated and scoped to the bearer token,
//  since accounts went in; nothing in the app showed it. The endpoint takes no
//  account id on purpose — a client that can name whose rides it wants will
//  eventually name someone else's.
//

import SwiftUI

struct HistoryPage: View {
    @Environment(Session.self) private var session

    /// Swapped for ``StubRideService`` in previews and tests.
    var service: RideService = HTTPRideService()

    private enum Phase {
        case loading
        case loaded([ServerRide])
        case failed(String)
    }

    @State private var phase: Phase = .loading

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
            case .loaded(let rides) where rides.isEmpty:
                ContentUnavailableView(
                    "No rides yet",
                    systemImage: "car",
                    description: Text("Rides you book will show up here.")
                )
            case .loaded(let rides):
                list(rides)
            case .failed(let reason):
                ContentUnavailableView {
                    Label("Couldn't load your rides", systemImage: "wifi.slash")
                } description: {
                    Text(reason)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            }
        }
        .navigationTitle("Your rides")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    // MARK: The list

    /// Two sections, because a ride that has not happened yet is the one thing
    /// a rider opens this screen to check, and burying it in date order among
    /// last month's trips is how it gets missed.
    private func list(_ rides: [ServerRide]) -> some View {
        List {
            let upcoming = rides.filter(\.isUpcoming)
            let past = rides.filter { !$0.isUpcoming }

            if !upcoming.isEmpty {
                Section("Upcoming") {
                    ForEach(upcoming) { row($0) }
                }
                Section("Past") {
                    ForEach(past) { row($0) }
                }
            } else {
                // No header at all rather than an empty one: a blank strip
                // above the first row reads as a rendering fault.
                Section {
                    ForEach(past) { row($0) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await load() }
    }

    private func row(_ ride: ServerRide) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(ride.dropoffName)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Text(ride.fare)
                    .font(.headline)
                    .monospacedDigit()
            }

            Text("from \(ride.pickupName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 6) {
                Text(ride.when)
                Text("·")
                Text(ride.status)
                    .foregroundStyle(ride.state == .cancelled ? .red : .secondary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    // MARK: Work

    private func load() async {
        do {
            phase = .loaded(try await service.rides())
        } catch let error as RideServiceError where error.isUnauthorized {
            // Same reasoning as the dispatch screen: a rider cannot act on the
            // word "unauthorized", but they can act on a login screen.
            session.signOut()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

// Internal rather than private so the tests can reach them: which rides count
// as upcoming is a rule, and a rule that only a screenshot checks is a rule
// that drifts.
extension ServerRide {
    /// Booked for a time that has not arrived, and not already over.
    var isUpcoming: Bool {
        guard let scheduledFor else { return false }
        return scheduledFor > .now && state != .cancelled && state != .completed
    }

    /// What this ride is, in the past tense where the past tense applies.
    ///
    /// Not ``ServerRideState/caption``: that is written for the rider who is
    /// in the car right now, where `completed` means "Arrived" and
    /// `requested` means "Finding a driver". In a list of bookings the first
    /// is simply wrong and the second is a lie about a ride that is not due
    /// until Tuesday.
    var status: String {
        switch state {
        case .requested:  isUpcoming ? "Scheduled" : "Waiting for a car"
        case .matched:    "Driver on the way"
        case .arrived:    "Driver waiting"
        case .inProgress: "On the way"
        case .completed:  "Completed"
        case .cancelled:  "Cancelled"
        }
    }

    /// The scheduled time if there is one, because that is the time the rider
    /// cares about; otherwise when they asked.
    var when: String {
        let date = scheduledFor ?? requestedAt
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    var fare: String {
        (Double(fareCents) / 100).formatted(.currency(code: "USD"))
    }
}

#Preview("With rides") {
    NavigationStack {
        HistoryPage(service: StubRideService())
    }
    .environment(Session(token: "preview-token"))
}

#Preview("Empty") {
    NavigationStack {
        HistoryPage(service: StubRideService(history: []))
    }
    .environment(Session(token: "preview-token"))
}

#Preview("Server down") {
    NavigationStack {
        HistoryPage(service: StubRideService(failure: .offline))
    }
    .environment(Session(token: "preview-token"))
}
