//
//  routes.swift
//  TaxiServer
//
//  The HTTP surface. Every handler does the same three things: decode, call the
//  store, encode. No business rules live here — an illegal transition is caught
//  by `RideState.applying`, not by an `if` in a route.
//

import Foundation
import Vapor
import RideKit

func routes(_ app: Application, store: Store) throws {

    // GET /health
    app.get("health") { _ async throws -> HealthResponse in
        let rides = await store.allRides()
        let free = await store.allDrivers().filter(\.isAvailable).count
        return HealthResponse(status: "ok", rides: rides.count, driversAvailable: free)
    }

    let v1 = app.grouped("v1")

    // GET /v1/drivers/nearby?lat=&lon=&class=single
    v1.get("drivers", "nearby") { req async throws -> Availability in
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

    // GET /v1/drivers
    v1.get("drivers") { _ async -> [Driver] in
        await store.allDrivers()
    }

    // POST /v1/rides
    v1.post("rides") { req async throws -> RideView in
        let body = try req.content.decode(CreateRideRequest.self)
        guard body.riders > 0, body.riders <= body.vehicleClass.seats else {
            throw Abort(.badRequest,
                        reason: "\(body.riders) riders will not fit in a \(body.vehicleClass.rawValue)")
        }
        guard body.fareCents > 0 else {
            throw Abort(.badRequest, reason: "fareCents must be positive")
        }

        let ride = Ride(
            pickup: body.pickup,
            dropoff: body.dropoff,
            pickupName: body.pickupName,
            dropoffName: body.dropoffName,
            vehicleClass: body.vehicleClass,
            riders: body.riders,
            fareCents: body.fareCents
        )
        let created = try await store.createRide(ride)
        return await view(of: created, store: store)
    }

    // GET /v1/rides
    v1.get("rides") { _ async -> [Ride] in
        await store.allRides()
    }

    // GET /v1/rides/:rideID
    v1.get("rides", ":rideID") { req async throws -> RideView in
        let id = try req.parameters.require("rideID")
        guard let ride = await store.ride(id) else {
            throw Abort(.notFound, reason: "no ride with id \(id)")
        }
        return await view(of: ride, store: store)
    }

    // POST /v1/rides/:rideID/events
    v1.post("rides", ":rideID", "events") { req async throws -> RideView in
        let id = try req.parameters.require("rideID")
        let body = try req.content.decode(RideEventRequest.self)
        guard let existing = await store.ride(id) else {
            throw Abort(.notFound, reason: "no ride with id \(id)")
        }

        let event = try body.domainEvent(driverID: existing.driverID)
        do {
            let updated = try await store.apply(event, to: id)
            return await view(of: updated, store: store)
        } catch let illegal as IllegalTransition {
            // 409, not 400: the request was well formed, the ride just is not in
            // a state where it means anything.
            throw Abort(.conflict, reason: illegal.description)
        }
    }

    // POST /v1/rides/:rideID/cancel — a shortcut for the commonest event
    v1.post("rides", ":rideID", "cancel") { req async throws -> RideView in
        let id = try req.parameters.require("rideID")
        do {
            let updated = try await store.apply(.cancelled(reason: "rider cancelled"), to: id)
            return await view(of: updated, store: store)
        } catch let illegal as IllegalTransition {
            throw Abort(.conflict, reason: illegal.description)
        } catch {
            throw Abort(.notFound, reason: "no ride with id \(id)")
        }
    }
}

/// Pairs a ride with its driver, if one has been assigned.
private func view(of ride: Ride, store: Store) async -> RideView {
    var driver: Driver?
    if let driverID = ride.driverID {
        driver = await store.driver(driverID)
    }
    return RideView(ride: ride, driver: driver)
}
