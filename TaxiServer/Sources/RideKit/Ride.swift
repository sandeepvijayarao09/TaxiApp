//
//  Ride.swift
//  RideKit
//

import Foundation

/// A ride, from request to drop-off.
///
/// `state` is private(set): the only way to change it is ``apply(_:at:)``, which
/// goes through the state machine. That is what stops a careless `ride.state =
/// .completed` from appearing in a route handler six months from now.
public struct Ride: Codable, Sendable, Identifiable {
    public let id: String
    /// Who booked it. Required, with no default, so that a route handler
    /// cannot create an unowned ride by forgetting an argument — the ride that
    /// belongs to nobody is the one everybody can cancel.
    public let accountID: String
    public let pickup: Coordinate
    public let dropoff: Coordinate
    public let pickupName: String
    public let dropoffName: String
    public let vehicleClass: VehicleClass
    public let riders: Int
    public let fareCents: Int
    public let requestedAt: Date

    public private(set) var state: RideState
    public private(set) var driverID: String?
    public private(set) var history: [Transition]

    /// One entry per accepted event. An audit trail, and the reason the driver
    /// app and the rider app can disagree about the time and still be reconciled.
    public struct Transition: Codable, Sendable, Equatable {
        public let event: String
        public let to: RideState
        public let at: Date
    }

    public init(
        id: String = UUID().uuidString,
        accountID: String,
        pickup: Coordinate,
        dropoff: Coordinate,
        pickupName: String,
        dropoffName: String,
        vehicleClass: VehicleClass,
        riders: Int,
        fareCents: Int,
        requestedAt: Date = Date()
    ) {
        self.id = id
        self.accountID = accountID
        self.pickup = pickup
        self.dropoff = dropoff
        self.pickupName = pickupName
        self.dropoffName = dropoffName
        self.vehicleClass = vehicleClass
        self.riders = riders
        self.fareCents = fareCents
        self.requestedAt = requestedAt
        self.state = .requested
        self.driverID = nil
        self.history = []
    }

    /// Applies an event, or throws ``IllegalTransition`` and changes nothing.
    public mutating func apply(_ event: RideEvent, at date: Date = Date()) throws {
        let next = try state.applying(event)
        if case .matched(let driverID) = event {
            self.driverID = driverID
        }
        state = next
        history.append(Transition(event: event.name, to: next, at: date))
    }
}
