//
//  Store.swift
//  TaxiServer
//
//  State lives here, in memory, behind an actor.
//
//  An actor rather than a dictionary plus a lock: two riders hitting `POST
//  /v1/rides` at the same moment must not be handed the same car, and the
//  compiler enforces that here instead of a reviewer having to spot it.
//
//  In memory means a restart forgets everything. That is a deliberate stopping
//  point, not an oversight — swapping in Postgres is a change to this one type
//  and nothing else, because nobody outside it touches the dictionaries.
//

import Foundation
import RideKit

actor Store {
    private var rides: [String: Ride] = [:]
    private var drivers: [String: Driver]

    init(fleet: [Driver] = Fleet.seed) {
        self.drivers = Dictionary(uniqueKeysWithValues: fleet.map { ($0.id, $0) })
    }

    // MARK: Drivers

    func allDrivers() -> [Driver] {
        Array(drivers.values).sorted { $0.id < $1.id }
    }

    func driver(_ id: String) -> Driver? {
        drivers[id]
    }

    func availability(near pickup: Coordinate, vehicleClass: VehicleClass) -> Availability {
        Dispatcher.availability(near: pickup, vehicleClass: vehicleClass, among: allDrivers())
    }

    // MARK: Rides

    func ride(_ id: String) -> Ride? {
        rides[id]
    }

    func allRides() -> [Ride] {
        Array(rides.values).sorted { $0.requestedAt > $1.requestedAt }
    }

    /// Every ride this account booked, newest first.
    func rides(ownedBy accountID: String) -> [Ride] {
        allRides().filter { $0.accountID == accountID }
    }

    /// A ride, but only if this account booked it.
    ///
    /// Someone else's ride is reported as missing rather than as forbidden.
    /// A 403 would confirm that the id exists, which turns the endpoint into a
    /// way to discover other people's rides one guess at a time; a 404 tells
    /// the caller only what they already knew.
    func ride(_ id: String, ownedBy accountID: String) throws -> Ride {
        guard let ride = rides[id], ride.accountID == accountID else {
            throw StoreError.rideNotFound(id)
        }
        return ride
    }

    /// Creates a ride and, if a car is free, matches it in the same step.
    ///
    /// Matching here rather than in a background job keeps the client simple: one
    /// request, and the response already says whether a driver was found. A real
    /// dispatcher would offer the ride to a driver and wait for them to accept.
    func createRide(_ ride: Ride, now: Date = Date()) throws -> Ride {
        rides[ride.id] = ride

        // A ride booked for later is stored and left alone. `tick` will pick
        // it up when its time comes.
        guard ride.isDue(at: now) else { return ride }

        return (try? match(ride.id, now: now)) ?? ride
    }

    /// Finds a car for one `requested` ride, if there is one free.
    @discardableResult
    private func match(_ rideID: String, now: Date) throws -> Ride {
        guard var ride = rides[rideID], ride.state == .requested else {
            throw StoreError.rideNotFound(rideID)
        }
        guard let car = Dispatcher.match(
            for: ride.pickup,
            vehicleClass: ride.vehicleClass,
            among: allDrivers()
        ) else {
            return ride   // stays `requested`; `tick` will try again
        }

        try ride.apply(.matched(driverID: car.id))
        drivers[car.id]?.isAvailable = false
        rides[rideID] = ride
        return ride
    }

    // MARK: Dispatch loop

    /// How fast an assigned car closes on its pickup, in metres per second.
    ///
    /// A real car in city traffic manages about 11. This is ten times that, so
    /// that a demo finishes while someone is still looking at it — the same
    /// compression the app's ride screen already applies to the journey
    /// itself. It is the one number here that is openly a lie.
    static let carSpeedMetresPerSecond = 110.0

    /// One pass of the dispatcher. Two jobs, both of which used to be missing.
    ///
    /// Before this existed, matching happened once, inside `createRide`. A
    /// ride created when every car was busy stayed `requested` for ever,
    /// because freeing a car did not make anything look at the rides that were
    /// waiting for one. That was the project's worst bug and it was in the
    /// README rather than in the code.
    ///
    /// Returns how many rides it matched, which is what the tests assert on.
    @discardableResult
    func tick(now: Date = Date(), elapsed: TimeInterval = 1) -> Int {
        // Oldest first, so waiting longer is worth something. Without an
        // ordering, whoever the dictionary happens to yield first wins, and a
        // rider can be skipped indefinitely.
        let waiting = rides.values
            .filter { $0.state == .requested && $0.isDue(at: now) }
            .sorted { $0.requestedAt < $1.requestedAt }

        var matched = 0
        for ride in waiting {
            let before = rides[ride.id]?.state
            _ = try? match(ride.id, now: now)
            if rides[ride.id]?.state != before { matched += 1 }
        }

        driveAssignedCars(elapsed: elapsed)
        return matched
    }

    /// Walks every car that is on its way to a pickup a little closer to it.
    ///
    /// Only `matched` cars move. Once the ride is `arrived` the car is at the
    /// kerb, and once it is `inProgress` the rider is in it and the app is
    /// drawing the route instead.
    private func driveAssignedCars(elapsed: TimeInterval) {
        let step = Self.carSpeedMetresPerSecond * elapsed
        for ride in rides.values where ride.state == .matched {
            guard let driverID = ride.driverID, let car = drivers[driverID] else { continue }
            drivers[driverID]?.location = car.location.moved(towards: ride.pickup, metres: step)
        }
    }

    /// Applies an event to a ride the given account booked.
    ///
    /// Ownership is checked here rather than in the route, so that there is no
    /// way to reach the state machine without passing it. A check in a handler
    /// is a check the next handler can forget.
    func apply(_ event: RideEvent, to rideID: String, ownedBy accountID: String) throws -> Ride {
        guard var ride = rides[rideID], ride.accountID == accountID else {
            throw StoreError.rideNotFound(rideID)
        }
        try ride.apply(event)

        if ride.state.isTerminal, let driverID = ride.driverID {
            drivers[driverID]?.isAvailable = true
        }

        rides[rideID] = ride
        return ride
    }
}

enum StoreError: Error, CustomStringConvertible {
    case rideNotFound(String)

    var description: String {
        switch self {
        case .rideNotFound(let id): "no ride with id \(id)"
        }
    }
}
