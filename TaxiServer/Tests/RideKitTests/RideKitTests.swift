//
//  RideKitTests.swift
//  RideKitTests
//
//  The domain has no web framework in it, so none of these tests start a server,
//  open a port or touch a database. That is the point of the split.
//

import Testing
import Foundation
@testable import RideKit

// MARK: - The state machine

@Suite("Ride state machine")
struct RideStateTests {

    @Test("The happy path runs request → matched → arrived → in progress → completed")
    func happyPath() throws {
        var state = RideState.requested
        state = try state.applying(.matched(driverID: "d-001"))
        #expect(state == .matched)
        state = try state.applying(.arrived)
        #expect(state == .arrived)
        state = try state.applying(.started)
        #expect(state == .inProgress)
        state = try state.applying(.completed)
        #expect(state == .completed)
    }

    @Test("A ride cannot be completed before it starts")
    func cannotCompleteUnstartedRide() {
        #expect(throws: IllegalTransition(from: .requested, event: "completed")) {
            try RideState.requested.applying(.completed)
        }
    }

    @Test("A ride cannot start before a driver arrives")
    func cannotStartBeforeArrival() {
        #expect(throws: IllegalTransition(from: .matched, event: "started")) {
            try RideState.matched.applying(.started)
        }
    }

    @Test("A driver cannot be matched twice")
    func cannotRematch() {
        #expect(throws: IllegalTransition(from: .matched, event: "matched")) {
            try RideState.matched.applying(.matched(driverID: "d-002"))
        }
    }

    @Test("A ride can be cancelled right up until the rider is in the car")
    func cancellableUntilPickup() throws {
        for state in [RideState.requested, .matched, .arrived] {
            #expect(try state.applying(.cancelled(reason: "test")) == .cancelled)
        }
    }

    @Test("A ride in progress can no longer be cancelled")
    func cannotCancelMidRide() {
        #expect(throws: IllegalTransition(from: .inProgress, event: "cancelled")) {
            try RideState.inProgress.applying(.cancelled(reason: "changed my mind"))
        }
    }

    @Test("Nothing moves a terminal ride", arguments: [RideState.completed, .cancelled])
    func terminalStatesAreFinal(_ state: RideState) {
        #expect(state.isTerminal)
        for event: RideEvent in [.matched(driverID: "d-001"), .arrived, .started,
                                 .completed, .cancelled(reason: "x")] {
            #expect(throws: (any Error).self) { try state.applying(event) }
        }
    }
}

// MARK: - Rides

@Suite("Ride")
struct RideTests {

    private func newRide(_ vehicleClass: VehicleClass = .single) -> Ride {
        Ride(
            accountID: "acct_test",
            pickup: Coordinate(latitude: 37.3297, longitude: -121.9024),
            dropoff: Coordinate(latitude: 37.3639, longitude: -121.9289),
            pickupName: "Diridon", dropoffName: "SJC",
            vehicleClass: vehicleClass, riders: 1, fareCents: 1372
        )
    }

    @Test("A new ride starts as requested with no driver and no history")
    func initialState() {
        let ride = newRide()
        #expect(ride.state == .requested)
        #expect(ride.driverID == nil)
        #expect(ride.history.isEmpty)
    }

    @Test("Matching records the driver")
    func matchingRecordsDriver() throws {
        var ride = newRide()
        try ride.apply(.matched(driverID: "d-003"))
        #expect(ride.driverID == "d-003")
        #expect(ride.state == .matched)
    }

    @Test("Every accepted event is written to the history")
    func historyIsAppendOnly() throws {
        var ride = newRide()
        try ride.apply(.matched(driverID: "d-003"))
        try ride.apply(.arrived)
        try ride.apply(.started)
        #expect(ride.history.map(\.event) == ["matched", "arrived", "started"])
        #expect(ride.history.map(\.to) == [.matched, .arrived, .inProgress])
    }

    @Test("A rejected event leaves the ride exactly as it was")
    func rejectedEventChangesNothing() throws {
        var ride = newRide()
        try ride.apply(.matched(driverID: "d-003"))
        let before = ride

        #expect(throws: (any Error).self) { try ride.apply(.completed) }

        #expect(ride.state == before.state)
        #expect(ride.driverID == before.driverID)
        #expect(ride.history.count == before.history.count)
    }
}

// MARK: - Dispatch

@Suite("Dispatcher")
struct DispatcherTests {

    private let diridon = Coordinate(latitude: 37.3297, longitude: -121.9024)

    @Test("The nearest free car of the right class wins")
    func picksNearest() throws {
        let match = try #require(
            Dispatcher.match(for: diridon, vehicleClass: .single, among: Fleet.seed)
        )
        let distances = Fleet.seed
            .filter { $0.vehicleClass == .single }
            .map { ($0.id, $0.location.distance(to: diridon)) }
        let closest = try #require(distances.min { $0.1 < $1.1 })
        #expect(match.id == closest.0)
    }

    @Test("A busy car is never offered")
    func skipsBusyDrivers() throws {
        var fleet = Fleet.seed
        let firstChoice = try #require(
            Dispatcher.match(for: diridon, vehicleClass: .single, among: fleet)
        )
        let index = try #require(fleet.firstIndex { $0.id == firstChoice.id })
        fleet[index].isAvailable = false

        let secondChoice = Dispatcher.match(for: diridon, vehicleClass: .single, among: fleet)
        #expect(secondChoice?.id != firstChoice.id)
    }

    @Test("A class with no free cars matches nobody")
    func noMatchWhenAllBusy() {
        let fleet = Fleet.seed.map { driver -> Driver in
            var d = driver
            if d.vehicleClass == .xl { d.isAvailable = false }
            return d
        }
        #expect(Dispatcher.match(for: diridon, vehicleClass: .xl, among: fleet) == nil)
    }

    @Test("Availability counts only cars of the asked-for class")
    func availabilityIsPerClass() {
        let xl = Dispatcher.availability(near: diridon, vehicleClass: .xl, among: Fleet.seed)
        let expected = Fleet.seed.filter { $0.vehicleClass == .xl }.count
        #expect(xl.nearby == expected)
        #expect(xl.free == expected)
        #expect(xl.nearestMetres != nil)
    }

    @Test("Free never exceeds nearby")
    func freeIsASubsetOfNearby() {
        for vehicleClass in VehicleClass.allCases {
            let a = Dispatcher.availability(near: diridon, vehicleClass: vehicleClass, among: Fleet.seed)
            #expect(a.free <= a.nearby)
        }
    }
}

// MARK: - Geography

@Suite("Geo")
struct GeoTests {

    @Test("Distance to yourself is zero")
    func zeroDistance() {
        let point = Coordinate(latitude: 37.3297, longitude: -121.9024)
        #expect(point.distance(to: point) == 0)
    }

    @Test("Diridon to SJC is about four and a half kilometres as the crow flies")
    func knownDistance() {
        // Straight line, not the 7.1 km the app's route reports — the road bends.
        let diridon = Coordinate(latitude: 37.3297, longitude: -121.9024)
        let airport = Coordinate(latitude: 37.3639, longitude: -121.9289)
        let metres = diridon.distance(to: airport)
        #expect(metres > 4_000 && metres < 5_000, "got \(metres) m")
    }

    @Test("Distance does not care which way round you ask")
    func symmetry() {
        let a = Coordinate(latitude: 37.33, longitude: -121.89)
        let b = Coordinate(latitude: 37.37, longitude: -121.93)
        #expect(abs(a.distance(to: b) - b.distance(to: a)) < 0.000_1)
    }
}
