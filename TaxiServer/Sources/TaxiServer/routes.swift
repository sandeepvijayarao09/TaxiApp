//
//  routes.swift
//  TaxiServer
//
//  The HTTP surface. Every handler does the same three things: decode, call the
//  store, encode. No business rules live here — an illegal transition is caught
//  by `RideState.applying`, not by an `if` in a route.
//
//  Two things are public: `/health`, and the two auth endpoints. Everything
//  else sits behind `AuthMiddleware`, which is a group rather than a per-route
//  decision on purpose. A route added to the wrong group is a mistake someone
//  can see; a route that forgot its own auth check is not.
//

import Foundation
import Vapor
import RideKit

/// How long a session token is good for.
///
/// Long, because there is no refresh token: when this expires the rider has to
/// type their password again. A real service issues a short access token —
/// minutes — alongside a refresh token it can revoke, which is what makes
/// signing someone out actually work.
private let sessionLifetime: TimeInterval = 24 * 60 * 60

/// How long a quoted fare stands.
///
/// Short, because a quote is a promise about traffic that is already changing.
/// It is also the window in which a stolen quote is worth anything.
private let quoteLifetime: TimeInterval = 2 * 60

func routes(_ app: Application, store: Store, accounts: Accounts, signer: Signer) throws {

    // MARK: Public

    // GET /health
    app.get("health") { _ async throws -> HealthResponse in
        let rides = await store.allRides()
        let free = await store.allDrivers().filter(\.isAvailable).count
        return HealthResponse(status: "ok", rides: rides.count, driversAvailable: free)
    }

    let v1 = app.grouped("v1")

    // POST /v1/auth/register
    v1.post("auth", "register") { req async throws -> SessionResponse in
        let body = try req.content.decode(CredentialsRequest.self)
        let account = try await accounts.register(email: body.email, password: body.password)
        return try session(for: account, signer: signer)
    }

    // POST /v1/auth/login
    v1.post("auth", "login") { req async throws -> SessionResponse in
        let body = try req.content.decode(CredentialsRequest.self)
        let account = try await accounts.authenticate(email: body.email, password: body.password)
        return try session(for: account, signer: signer)
    }

    // MARK: Everything below needs a bearer token

    let auth = v1.grouped(AuthMiddleware(signer: signer))

    // GET /v1/me — who the token says you are. Useful for the app to check a
    // stored token is still good without booking anything.
    auth.get("me") { req async throws -> SessionResponse in
        let id = try req.accountID()
        guard let account = await accounts.account(id: id) else {
            // A validly signed token for an account that no longer exists.
            // Possible here because accounts live in memory and the signing
            // key can outlive them when it comes from the environment.
            throw Abort(.unauthorized, reason: "account no longer exists")
        }
        return SessionResponse(token: "", expiresInSeconds: 0,
                               accountID: account.id, email: account.email,
                               displayName: account.displayName,
                               memberSince: account.createdAt)
    }

    // PATCH /v1/me — what the rider would like to be called.
    //
    // The id comes from the token and nowhere else, so this endpoint cannot
    // be pointed at somebody else's account however it is called.
    auth.patch("me") { req async throws -> SessionResponse in
        let id = try req.accountID()
        let body = try req.content.decode(ProfileUpdate.self)
        let account = try await accounts.rename(id: id, to: body.displayName)
        return SessionResponse(token: "", expiresInSeconds: 0,
                               accountID: account.id, email: account.email,
                               displayName: account.displayName,
                               memberSince: account.createdAt)
    }

    // GET /v1/drivers/nearby?lat=&lon=&class=single
    auth.get("drivers", "nearby") { req async throws -> Availability in
        let lat = try req.query.get(Double.self, at: "lat")
        let lon = try req.query.get(Double.self, at: "lon")
        let raw = (try? req.query.get(String.self, at: "class")) ?? "single"
        guard let vehicleClass = VehicleClass(rawValue: raw) else {
            throw Abort(.badRequest, reason: "unknown class '\(raw)'")
        }
        return await store.availability(
            near: Coordinate(latitude: lat, longitude: lon),
            vehicleClass: vehicleClass
        )
    }

    // GET /v1/drivers — the whole fleet, positions included. Behind auth
    // because where every car is sitting is not public information.
    auth.get("drivers") { _ async -> [Driver] in
        await store.allDrivers()
    }

    // POST /v1/quotes
    //
    // The server prices the journey and signs the result. The client chose the
    // route; it does not get to choose the number.
    auth.post("quotes") { req async throws -> QuoteResponse in
        let accountID = try req.accountID()
        let body = try req.content.decode(QuoteRequest.self)

        guard body.riders > 0, body.riders <= body.vehicleClass.seats else {
            throw Abort(.badRequest,
                        reason: "\(body.riders) riders will not fit in a \(body.vehicleClass.rawValue)")
        }
        guard Fare.isPlausible(metres: body.metres, seconds: body.seconds) else {
            throw Abort(.badRequest, reason: "that journey is not possible")
        }

        let cents = Fare.cents(metres: body.metres,
                               seconds: body.seconds,
                               vehicleClass: body.vehicleClass)

        let quote = try signer.sign(
            QuoteClaims(accountID: accountID,
                        fareCents: cents,
                        vehicleClass: body.vehicleClass,
                        riders: body.riders,
                        metres: body.metres,
                        seconds: body.seconds),
            purpose: .quote,
            lifetime: quoteLifetime
        )

        return QuoteResponse(fareCents: cents,
                             quote: quote,
                             expiresInSeconds: Int(quoteLifetime))
    }

    // POST /v1/rides
    auth.post("rides") { req async throws -> RideView in
        let accountID = try req.accountID()
        let body = try req.content.decode(CreateRideRequest.self)

        let claims = try signer.verify(body.quote, purpose: .quote, as: QuoteClaims.self)

        // A quote is issued to one rider. Without this, a cheap quote could be
        // handed around — the signature would still check out, because it is a
        // real quote; it is just not yours.
        guard claims.accountID == accountID else {
            throw Abort(.unauthorized, reason: "that quote was issued to someone else")
        }

        // A booking for the past is a booking for now. Rejecting it would
        // turn a slow network into an error the rider cannot act on.
        let scheduledFor = body.scheduledFor.flatMap { $0 > Date() ? $0 : nil }

        let ride = Ride(
            accountID: accountID,
            pickup: body.pickup,
            dropoff: body.dropoff,
            pickupName: body.pickupName,
            dropoffName: body.dropoffName,
            vehicleClass: claims.vehicleClass,
            riders: claims.riders,
            fareCents: claims.fareCents,
            scheduledFor: scheduledFor
        )
        let created = try await store.createRide(ride)
        return await view(of: created, store: store)
    }

    // GET /v1/rides — your rides, not everyone's.
    auth.get("rides") { req async throws -> [Ride] in
        await store.rides(ownedBy: try req.accountID())
    }

    // GET /v1/rides/:rideID
    auth.get("rides", ":rideID") { req async throws -> RideView in
        let accountID = try req.accountID()
        let id = try req.parameters.require("rideID")
        do {
            return await view(of: try await store.ride(id, ownedBy: accountID), store: store)
        } catch {
            throw Abort(.notFound, reason: "no ride with id \(id)")
        }
    }

    // POST /v1/rides/:rideID/events
    auth.post("rides", ":rideID", "events") { req async throws -> RideView in
        let accountID = try req.accountID()
        let id = try req.parameters.require("rideID")
        let body = try req.content.decode(RideEventRequest.self)

        let existing = try? await store.ride(id, ownedBy: accountID)
        guard let existing else { throw Abort(.notFound, reason: "no ride with id \(id)") }

        let event = try body.domainEvent(driverID: existing.driverID)
        do {
            let updated = try await store.apply(event, to: id, ownedBy: accountID)
            return await view(of: updated, store: store)
        } catch let illegal as IllegalTransition {
            // 409, not 400: the request was well formed, the ride just is not in
            // a state where it means anything.
            throw Abort(.conflict, reason: illegal.description)
        }
    }

    // POST /v1/rides/:rideID/cancel — a shortcut for the commonest event
    auth.post("rides", ":rideID", "cancel") { req async throws -> RideView in
        let accountID = try req.accountID()
        let id = try req.parameters.require("rideID")
        do {
            let updated = try await store.apply(.cancelled(reason: "rider cancelled"),
                                                to: id, ownedBy: accountID)
            return await view(of: updated, store: store)
        } catch let illegal as IllegalTransition {
            throw Abort(.conflict, reason: illegal.description)
        } catch {
            throw Abort(.notFound, reason: "no ride with id \(id)")
        }
    }
}

/// Issues a session token for an account that has just proved who it is.
private func session(for account: Account, signer: Signer) throws -> SessionResponse {
    SessionResponse(
        token: try signer.sign(SessionClaims(accountID: account.id),
                               purpose: .session,
                               lifetime: sessionLifetime),
        expiresInSeconds: Int(sessionLifetime),
        accountID: account.id,
        email: account.email,
        displayName: account.displayName,
        memberSince: account.createdAt
    )
}

/// Pairs a ride with its driver, if one has been assigned.
private func view(of ride: Ride, store: Store) async -> RideView {
    var driver: Driver?
    if let driverID = ride.driverID {
        driver = await store.driver(driverID)
    }
    return RideView(ride: ride, driver: driver)
}
