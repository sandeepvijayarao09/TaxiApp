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

extension Coordinate: Content {}
extension Driver: Content {}
extension Ride: Content {}
extension Availability: Content {}

// MARK: - Accounts

/// `POST /v1/auth/register` and `POST /v1/auth/login`
struct CredentialsRequest: Content {
    let email: String
    let password: String
}

/// What a successful register or login returns.
///
/// The password never comes back, and neither does the hash. The token is the
/// only thing the client keeps.
struct SessionResponse: Content {
    let token: String
    let expiresInSeconds: Int
    let accountID: String
    let email: String
    /// What the rider is called, when they have said. Absent, not empty, when
    /// they have not: "" would be a name they chose.
    let displayName: String?
    /// When the account was opened. The app's account screen is the only
    /// caller that wants it, and it would otherwise need a second endpoint to
    /// learn one date the server already had in hand.
    let memberSince: Date
}

/// `PATCH /v1/me`
///
/// One field, and it is optional twice over: absent means "leave it alone",
/// present and blank means "clear it".
struct ProfileUpdate: Content {
    var displayName: String?
}

// MARK: - Quotes

/// `POST /v1/quotes`
///
/// The client sends the route because only the client has one: it is the side
/// that talked to the directions API. It does not send a price.
struct QuoteRequest: Content {
    let pickup: Coordinate
    let dropoff: Coordinate
    let metres: Double
    let seconds: Double
    let vehicleClass: VehicleClass
    let riders: Int
}

/// A price this server named, and the signed token that proves it did.
struct QuoteResponse: Content {
    let fareCents: Int
    let quote: String
    let expiresInSeconds: Int
}

// MARK: - Rides

/// `POST /v1/rides`
///
/// No `fareCents`. The price, the vehicle class and the rider count are read
/// out of the signed quote, which is the whole point: the client can choose
/// which quote to redeem, and nothing about what it says.
struct CreateRideRequest: Content {
    let pickup: Coordinate
    let dropoff: Coordinate
    let pickupName: String
    let dropoffName: String
    let quote: String
    /// When the rider wants collecting. Absent or null means now.
    ///
    /// Not inside the quote: booking ahead does not change the price here, and
    /// putting it in the signature would mean re-quoting every time the rider
    /// nudged the time picker.
    let scheduledFor: Date?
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
