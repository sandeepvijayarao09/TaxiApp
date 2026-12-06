//
//  TaxiAppTests.swift
//  TaxiAppTests
//
//  Created by Sandeep Vijayarao on 12/5/26.
//
//  Every test here runs without a simulator window and without a network,
//  because `Models.swift` imports neither SwiftUI nor MapKit and the network
//  layer sits behind the `TripPlanner` protocol. That is the whole reason the
//  code is split the way it is.
//

import Testing
import Foundation
import CoreLocation
@testable import TaxiApp

// MARK: - Helpers

private func trip(km: Double, minutes: Double) -> Trip {
    Trip(
        start: CLLocationCoordinate2D(latitude: 37.33, longitude: -121.89),
        end: CLLocationCoordinate2D(latitude: 37.36, longitude: -121.92),
        meters: km * 1000,
        seconds: minutes * 60,
        steps: [],
        shape: []
    )
}

// MARK: - Fares

@Suite("Fares")
struct FareTests {

    @Test("Share undercuts Single, which undercuts XL")
    func productsAreOrderedByPrice() {
        let t = trip(km: 10, minutes: 15)
        let share = Fare.price(for: .share, on: t)
        let single = Fare.price(for: .single, on: t)
        let xl = Fare.price(for: .xl, on: t)
        #expect(share < single)
        #expect(single < xl)
    }

    @Test("A longer journey costs more than a shorter one of equal duration")
    func priceRisesWithDistance() {
        let near = Fare.price(for: .single, on: trip(km: 5, minutes: 20))
        let far = Fare.price(for: .single, on: trip(km: 20, minutes: 20))
        #expect(far > near)
    }

    @Test("A slower journey costs more than a quicker one of equal distance")
    func priceRisesWithDuration() {
        let quick = Fare.price(for: .single, on: trip(km: 10, minutes: 10))
        let slow = Fare.price(for: .single, on: trip(km: 10, minutes: 40))
        #expect(slow > quick)
    }

    @Test("A trivial hop still charges the minimum fare")
    func shortTripHitsTheFloor() {
        let price = Fare.price(for: .share, on: trip(km: 0.1, minutes: 1))
        #expect(price == Fare.minimum)
    }

    @Test("Every fare is a whole number of cents")
    func pricesAreRoundedToCents() {
        // Compared with a tolerance, not for exact equality. `Double` is binary and
        // cannot hold every decimal cent: a 13.7 km Share ride prices at 17.69, and
        // 17.69 * 100 evaluates to 1769.0000000000002. The rounding in `Fare.price`
        // is correct; it is this multiplication back that reintroduces the error.
        //
        // The lesson is about the type, not the test. Money that is added up,
        // invoiced or reconciled should be stored as integer cents or `Decimal`.
        // A single displayed fare in a demo app is the one case where `Double` is
        // defensible, and this comment is the reason it was a deliberate choice.
        for kind in RideKind.allCases {
            let cents = Fare.price(for: kind, on: trip(km: 13.7, minutes: 22)) * 100
            #expect(abs(cents - cents.rounded()) < 0.001, "\(kind.name) produced a fraction of a cent")
        }
    }
}

// MARK: - Ride options

@Suite("Ride options")
struct RideOptionTests {

    @Test("All three products are offered, in menu order")
    func allProductsInOrder() {
        let options = RideOption.all(for: .sample)
        #expect(options.map(\.kind) == [.share, .single, .xl])
    }

    @Test("Identity is stable across rebuilds")
    func identifiersAreStable() {
        // A stored `UUID()` would fail this, and would silently break selection
        // in the list every time the options were recomputed.
        let first = RideOption.all(for: .sample).map(\.id)
        let second = RideOption.all(for: .sample).map(\.id)
        #expect(first == second)
    }
}

// MARK: - Planning

@Suite("Trip planning")
struct TripPlannerTests {

    @Test("A planned trip becomes three priced options")
    func stubPlannerProducesOptions() async throws {
        let planned = try await StubTripPlanner().plan(from: "A", to: "B")
        let options = RideOption.all(for: planned)
        #expect(options.count == 3)
        #expect(options.allSatisfy { $0.price >= Fare.minimum })
    }

    @Test("A failure is thrown, not swallowed")
    func failureSurfaces() async {
        let planner = StubTripPlanner(failure: .noRoute)
        await #expect(throws: TripError.noRoute) {
            try await planner.plan(from: "A", to: "B")
        }
    }

    @Test("An unknown place names itself in the error")
    func unknownPlaceIsNamed() async {
        let planner = StubTripPlanner(failure: .placeNotFound("Atlantis"))
        do {
            _ = try await planner.plan(from: "A", to: "Atlantis")
            Issue.record("expected the planner to throw")
        } catch let error as TripError {
            #expect(error.errorDescription?.contains("Atlantis") == true)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }
}

// MARK: - Booking

@Suite("Booking")
struct BookingTests {

    @Test("A route cannot be requested until both ends are given")
    func canSearchRequiresBothEnds() {
        let booking = Booking()
        booking.destination = ""
        #expect(booking.canSearch == false)

        booking.destination = "   "
        #expect(booking.canSearch == false, "whitespace is not a destination")

        booking.destination = "SJC Airport"
        #expect(booking.canSearch)
    }

    @Test("Arrival is pickup wait plus driving time")
    func dropoffFollowsPickup() throws {
        let booking = Booking()
        booking.trip = .sample
        booking.selected = RideOption.all(for: .sample).first { $0.kind == .single }

        let pickup = try #require(booking.pickupETA)
        let dropoff = try #require(booking.dropoffETA)
        let gap = dropoff.timeIntervalSince(pickup)
        #expect(abs(gap - Trip.sample.seconds) < 1)
    }

    @Test("Ending a ride clears the booking but keeps the rider's start")
    func resetClearsTheJourney() {
        let booking = Booking()
        booking.start = "San Jose Diridon Station"
        booking.destination = "SJC Airport"
        booking.trip = .sample
        booking.selected = RideOption.all(for: .sample).first
        booking.serverRideID = "r-1"
        booking.serverDriver = ServerDriver(id: "d-003", name: "T", vehicle: "V",
                                            plate: "P", rating: 4.7,
                                            location: ServerCoordinate(latitude: 37.33,
                                                                       longitude: -121.90))
        booking.serverState = .inProgress

        booking.reset()

        #expect(booking.destination.isEmpty)
        #expect(booking.trip == nil)
        #expect(booking.selected == nil)
        #expect(booking.serverRideID == nil)
        #expect(booking.serverDriver == nil)
        #expect(booking.serverState == nil)
        #expect(booking.start == "San Jose Diridon Station")
    }
}
