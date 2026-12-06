//
//  RideService.swift
//  TaxiApp
//
//  The app's side of the contract with TaxiServer.
//
//  MapKit answers "how do I get there". This answers "who is driving me and what
//  is happening now". The two are deliberately separate: routing is a public
//  service, dispatch is ours.
//
//  The types below mirror `Sources/RideKit` in the server package. They are
//  duplicated rather than shared because the app is an Xcode project and the
//  server is a SwiftPM package; a real system would share one package and delete
//  half this file. `ContractTests` guards the duplication against drift.
//

import Foundation
import CoreLocation

// MARK: - Wire types

/// Mirrors `RideKit.Coordinate`.
struct ServerCoordinate: Codable, Hashable {
    let latitude: Double
    let longitude: Double

    init(_ coordinate: CLLocationCoordinate2D) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }
}

/// Mirrors `RideKit.RideState`. The raw values are the contract.
enum ServerRideState: String, Codable {
    case requested, matched, arrived, inProgress, completed, cancelled

    /// What to tell the rider.
    var caption: String {
        switch self {
        case .requested:  "Finding a driver"
        case .matched:    "Driver on the way"
        case .arrived:    "Your driver is here"
        case .inProgress: "On the way"
        case .completed:  "Arrived"
        case .cancelled:  "Cancelled"
        }
    }
}

/// Mirrors `RideKit.Driver`. Extra fields the server sends are ignored.
struct ServerDriver: Codable, Hashable {
    let id: String
    let name: String
    let vehicle: String
    let plate: String
    let rating: Double
}

/// Mirrors `RideKit.Ride`, minus the fields the app does not read.
struct ServerRide: Codable {
    let id: String
    let state: ServerRideState
    let driverID: String?
    let fareCents: Int
    let pickupName: String
    let dropoffName: String
}

/// The server's `RideView`: a ride and, when assigned, its driver.
struct RideView: Codable {
    let ride: ServerRide
    let driver: ServerDriver?
}

/// Mirrors `RideKit.Availability`.
struct ServerAvailability: Codable, Equatable {
    let nearby: Int
    let free: Int
    let nearestMetres: Double?
}

// MARK: - Errors

/// Vapor's error shape: `{"error": true, "reason": "..."}`.
private struct ServerErrorBody: Decodable {
    let reason: String
}

enum RideServiceError: LocalizedError {
    case offline
    case rejected(status: Int, reason: String)

    var errorDescription: String? {
        switch self {
        case .offline:
            "Can't reach the ride service. Is TaxiServer running?"
        case .rejected(_, let reason):
            reason
        }
    }
}

// MARK: - Service

/// Everything the app asks of the dispatch server.
protocol RideService: Sendable {
    func availability(near pickup: CLLocationCoordinate2D, vehicleClass: String) async throws -> ServerAvailability
    func createRide(_ request: CreateRide) async throws -> RideView
    func send(event: String, rideID: String) async throws -> RideView
}

/// What the app posts to start a ride.
struct CreateRide: Encodable {
    let pickup: ServerCoordinate
    let dropoff: ServerCoordinate
    let pickupName: String
    let dropoffName: String
    let vehicleClass: String
    let riders: Int
    let fareCents: Int
}

/// Talks to TaxiServer over HTTP.
///
/// The simulator shares the Mac's network stack, so `localhost` here is the same
/// `localhost` the server binds to — no port forwarding, no LAN address.
struct HTTPRideService: RideService {
    var baseURL = URL(string: "http://localhost:8099")!

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    func availability(near pickup: CLLocationCoordinate2D, vehicleClass: String) async throws -> ServerAvailability {
        var components = URLComponents(
            url: baseURL.appending(path: "v1/drivers/nearby"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(pickup.latitude)),
            URLQueryItem(name: "lon", value: String(pickup.longitude)),
            URLQueryItem(name: "class", value: vehicleClass)
        ]
        return try await get(components.url!)
    }

    func createRide(_ request: CreateRide) async throws -> RideView {
        try await post(baseURL.appending(path: "v1/rides"), body: request)
    }

    func send(event: String, rideID: String) async throws -> RideView {
        struct Body: Encodable { let event: String }
        return try await post(
            baseURL.appending(path: "v1/rides/\(rideID)/events"),
            body: Body(event: event)
        )
    }

    // MARK: Plumbing

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        try await perform(URLRequest(url: url))
    }

    private func post<Body: Encodable, T: Decodable>(_ url: URL, body: Body) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await perform(request)
    }

    /// One place where every response is checked, so no caller can forget.
    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw RideServiceError.offline
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // The server's errors are already written for a person; show them
            // rather than inventing a worse message here.
            let reason = (try? decoder.decode(ServerErrorBody.self, from: data))?.reason
                ?? "The ride service returned \(status)."
            throw RideServiceError.rejected(status: status, reason: reason)
        }
        return try decoder.decode(T.self, from: data)
    }
}

/// Answers from memory, for previews and tests.
struct StubRideService: RideService {
    var availability = ServerAvailability(nearby: 3, free: 3, nearestMetres: 115)
    var driver = ServerDriver(id: "d-003", name: "Tomás Herrera",
                              vehicle: "Honda Accord", plate: "6QMN503", rating: 4.7)
    var failure: RideServiceError?

    func availability(near pickup: CLLocationCoordinate2D, vehicleClass: String) async throws -> ServerAvailability {
        if let failure { throw failure }
        return availability
    }

    func createRide(_ request: CreateRide) async throws -> RideView {
        if let failure { throw failure }
        return view(state: .matched, request: request)
    }

    func send(event: String, rideID: String) async throws -> RideView {
        if let failure { throw failure }
        let state: ServerRideState = switch event {
        case "arrived": .arrived
        case "started": .inProgress
        case "completed": .completed
        default: .cancelled
        }
        return RideView(
            ride: ServerRide(id: rideID, state: state, driverID: driver.id,
                             fareCents: 1370, pickupName: "Diridon", dropoffName: "SJC"),
            driver: driver
        )
    }

    private func view(state: ServerRideState, request: CreateRide) -> RideView {
        RideView(
            ride: ServerRide(id: "stub-ride", state: state, driverID: driver.id,
                             fareCents: request.fareCents,
                             pickupName: request.pickupName,
                             dropoffName: request.dropoffName),
            driver: driver
        )
    }
}
