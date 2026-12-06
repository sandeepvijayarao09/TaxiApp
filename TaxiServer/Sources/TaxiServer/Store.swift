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
    func createRide(_ ride: Ride) throws -> Ride {
        var ride = ride
        rides[ride.id] = ride

        guard let match = Dispatcher.match(
            for: ride.pickup,
            vehicleClass: ride.vehicleClass,
            among: allDrivers()
        ) else {
            return ride   // stays `requested`; the rider keeps waiting
        }

        try ride.apply(.matched(driverID: match.id))
        drivers[match.id]?.isAvailable = false
        rides[ride.id] = ride
        return ride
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
