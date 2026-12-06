//
//  DTO.swift
//  TaxiServer
//
//  The wire contract. These shapes are what the iOS app decodes, so a change
//  here is a breaking change there — keep them boring.
//

import Foundation
import Vapor
import RideKit

extension Coordinate: @retroactive Content {}
extension Driver: @retroactive Content {}
extension Ride: @retroactive Content {}
extension Availability: @retroactive Content {}

/// `POST /v1/rides`
struct CreateRideRequest: Content {
    let pickup: Coordinate
    let dropoff: Coordinate
    let pickupName: String
    let dropoffName: String
    let vehicleClass: VehicleClass
    let riders: Int
    /// Sent by the client, which computed it from the route it already has.
    /// A real system prices on the server so the client cannot choose its fare.
    let fareCents: Int
}

/// `POST /v1/rides/:id/events`
struct RideEventRequest: Content {
    let event: String
    let reason: String?

    /// Maps the wire name onto a domain event.
    func domainEvent(driverID: String?) throws -> RideEvent {
        switch event {
        case "matched":
            guard let driverID else {
                throw Abort(.badRequest, reason: "matched needs a driverID")
            }
            return .matched(driverID: driverID)
        case "arrived":   return .arrived
        case "started":   return .started
        case "completed": return .completed
        case "cancelled": return .cancelled(reason: reason ?? "rider cancelled")
        default:
            throw Abort(.badRequest, reason: "unknown event '\(event)'")
        }
    }
}

/// What a ride looks like to the app: the ride plus the driver, so the client
/// does not have to make a second call to show a name and a number plate.
struct RideView: Content {
    let ride: Ride
    let driver: Driver?
}

struct HealthResponse: Content {
    let status: String
    let rides: Int
    let driversAvailable: Int
}
