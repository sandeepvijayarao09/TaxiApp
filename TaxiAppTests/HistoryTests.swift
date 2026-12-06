//
//  HistoryTests.swift
//  TaxiAppTests
//
//  The history screen reads `GET /v1/rides`, which returns the server's own
//  `Ride` — a bigger type than the app's `ServerRide`. These check that the
//  subset still decodes, and that "upcoming" means what the rider thinks.
//

import Testing
import Foundation
@testable import TaxiApp

@Suite("Ride history")
struct HistoryTests {

    private func ride(
        state: ServerRideState = .completed,
        requestedAt: Date = Date(timeIntervalSince1970: 1_796_000_000),
        scheduledFor: Date? = nil
    ) -> ServerRide {
        ServerRide(id: "r-1", state: state, driverID: "d-003", fareCents: 1272,
                   pickupName: "Diridon", dropoffName: "Santana Row",
                   requestedAt: requestedAt, vehicleClass: "single", riders: 1,
                   scheduledFor: scheduledFor)
    }

    @Test("A ride booked for later, still waiting, is upcoming")
    func scheduledRideIsUpcoming() {
        let later = Date.now.addingTimeInterval(3600)
        #expect(ride(state: .requested, scheduledFor: later).isUpcoming)
    }

    @Test("A ride for now is never upcoming, whatever its state")
    func unscheduledRideIsNeverUpcoming() {
        for state in [ServerRideState.requested, .matched, .inProgress, .completed] {
            #expect(ride(state: state).isUpcoming == false)
        }
    }

    @Test("A scheduled ride that was cancelled or finished has stopped being upcoming")
    func finishedScheduledRideIsNotUpcoming() {
        let later = Date.now.addingTimeInterval(3600)
        #expect(ride(state: .cancelled, scheduledFor: later).isUpcoming == false)
        #expect(ride(state: .completed, scheduledFor: later).isUpcoming == false)
    }

    @Test("A scheduled time that has passed is no longer upcoming")
    func pastScheduledRideIsNotUpcoming() {
        let earlier = Date.now.addingTimeInterval(-60)
        #expect(ride(state: .requested, scheduledFor: earlier).isUpcoming == false)
    }

    /// The server sends `Ride`, which carries a dozen fields this screen does
    /// not use, and omits `scheduledFor` entirely when the ride is for now.
    @Test("The server's own ride JSON decodes into the app's subset")
    func serverRideDecodes() throws {
        let json = """
        {
          "id": "r-7",
          "accountID": "acct_1",
          "pickup": { "latitude": 37.3297, "longitude": -121.9024 },
          "dropoff": { "latitude": 37.3639, "longitude": -121.9289 },
          "pickupName": "San Jose Diridon",
          "dropoffName": "SJC Airport",
          "vehicleClass": "single",
          "riders": 2,
          "fareCents": 1164,
          "requestedAt": "2026-12-08T18:30:00Z",
          "state": "requested",
          "history": []
        }
        """
        let decoded = try Wire.decoder.decode(ServerRide.self, from: Data(json.utf8))

        #expect(decoded.id == "r-7")
        #expect(decoded.fareCents == 1164)
        #expect(decoded.riders == 2)
        #expect(decoded.driverID == nil)
        #expect(decoded.scheduledFor == nil)
        #expect(decoded.requestedAt == Date(timeIntervalSince1970: 1_796_754_600))
    }
}

extension HistoryTests {

    /// The live ride screen and the history list need different words for the
    /// same state, which is the whole reason `status` exists.
    @Test("History wording is not the live ride screen's wording")
    func statusReadsAsHistory() {
        let finished = ride(state: .completed)
        #expect(finished.status == "Completed")
        #expect(finished.state.caption == "Arrived")

        let scheduled = ride(state: .requested, scheduledFor: .now.addingTimeInterval(3600))
        #expect(scheduled.status == "Scheduled")

        let queued = ride(state: .requested)
        #expect(queued.status == "Waiting for a car")
    }
}
