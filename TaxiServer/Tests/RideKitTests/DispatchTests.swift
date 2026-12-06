//
//  DispatchTests.swift
//  RideKitTests
//
//  The two domain pieces the dispatcher loop is built on: a car that can be
//  moved towards a point, and a ride that knows whether it is due yet.
//

import Testing
import Foundation
@testable import RideKit

@Suite("Moving a car")
struct MovementTests {

    private let diridon = Coordinate(latitude: 37.3297, longitude: -121.9024)
    private let airport = Coordinate(latitude: 37.3639, longitude: -121.9289)

    @Test("A step towards the target reduces the distance by that step")
    func stepsShortenTheGap() {
        let before = diridon.distance(to: airport)
        let after = diridon.moved(towards: airport, metres: 500).distance(to: airport)
        #expect(after < before)
        // Straight-line interpolation, so the gap should close by very nearly
        // the step. A loose tolerance because the earth is curved.
        #expect(abs((before - after) - 500) < 5)
    }

    @Test("A car never overshoots its pickup")
    func doesNotOvershoot() {
        // A step far longer than the journey must land exactly on the target,
        // not sail past it and then spend every later tick coming back.
        let arrived = diridon.moved(towards: airport, metres: 1_000_000)
        #expect(arrived.latitude == airport.latitude)
        #expect(arrived.longitude == airport.longitude)
    }

    @Test("Repeated steps converge on the pickup and stay there")
    func convergesAndStops() {
        var car = diridon
        for _ in 0..<200 {
            car = car.moved(towards: airport, metres: 110)
        }
        #expect(car.distance(to: airport) < 1)

        // Once there, more ticks must not move it again.
        let parked = car.moved(towards: airport, metres: 110)
        #expect(parked.distance(to: airport) < 1)
    }

    @Test("A zero or negative step moves nothing")
    func ignoresEmptySteps() {
        #expect(diridon.moved(towards: airport, metres: 0).distance(to: diridon) == 0)
        #expect(diridon.moved(towards: airport, metres: -5).distance(to: diridon) == 0)
    }
}

@Suite("Scheduled rides")
struct ScheduleTests {

    private func ride(scheduledFor: Date?) -> Ride {
        Ride(
            accountID: "acct_test",
            pickup: Coordinate(latitude: 37.3297, longitude: -121.9024),
            dropoff: Coordinate(latitude: 37.3639, longitude: -121.9289),
            pickupName: "Diridon", dropoffName: "SJC",
            vehicleClass: .single, riders: 1, fareCents: 1197,
            scheduledFor: scheduledFor
        )
    }

    @Test("A ride with no scheduled time is due immediately")
    func immediateIsDue() {
        #expect(ride(scheduledFor: nil).isDue())
    }

    @Test("A ride booked for later is not due yet")
    func futureIsNotDue() {
        let now = Date()
        #expect(ride(scheduledFor: now.addingTimeInterval(3600)).isDue(at: now) == false)
    }

    @Test("A ride becomes due once its time arrives")
    func becomesDue() {
        let now = Date()
        let soon = now.addingTimeInterval(600)
        let booked = ride(scheduledFor: soon)
        #expect(booked.isDue(at: now) == false)
        #expect(booked.isDue(at: soon))
        #expect(booked.isDue(at: soon.addingTimeInterval(1)))
    }
}
