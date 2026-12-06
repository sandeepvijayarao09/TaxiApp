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

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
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
    /// Where the car is right now. The server moves it a step closer to the
    /// pickup on every dispatcher tick, so re-reading the ride is what makes
    /// it crawl across the rider's map.
    let location: ServerCoordinate
}

/// Mirrors `RideKit.Ride`, minus the fields the app does not read.
struct ServerRide: Codable, Identifiable {
    let id: String
    let state: ServerRideState
    let driverID: String?
    let fareCents: Int
    let pickupName: String
    let dropoffName: String
    let requestedAt: Date
    let vehicleClass: String
    let riders: Int
    /// Set only when the rider booked ahead. It is what tells the app that a
    /// ride with no driver is waiting for its hour, rather than for a car.
    var scheduledFor: Date? = nil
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

    /// The token was missing, expired or not ours. Callers use this to send
    /// the rider back to the login screen rather than showing them an error
    /// they cannot act on.
    var isUnauthorized: Bool {
        if case .rejected(let status, _) = self { return status == 401 }
        return false
    }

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
    func quote(_ request: QuoteRequest) async throws -> QuoteResponse
    func createRide(_ request: CreateRide) async throws -> RideView
    func send(event: String, rideID: String) async throws -> RideView
    /// Re-reads a ride. Used to follow the car in, since this server pushes
    /// nothing — a real one would hold a socket open instead of being asked
    /// the same question every two seconds.
    /// Every ride this account has booked, newest first. The server scopes
    /// it to the bearer token; there is no account id in the request, because
    /// a client that can name whose rides it wants will eventually name
    /// someone else's.
    func rides() async throws -> [ServerRide]

    func ride(id: String) async throws -> RideView
}

/// Asks the server what a journey costs.
///
/// The app sends the route because the app is the side that has one — it
/// talked to the directions API and the server did not. It does not send a
/// price, because the price is the server's to decide.
struct QuoteRequest: Encodable {
    let pickup: ServerCoordinate
    let dropoff: ServerCoordinate
    let metres: Double
    let seconds: Double
    let vehicleClass: String
    let riders: Int
}

/// The price the server named, and its signature over it.
///
/// `quote` is opaque here on purpose. The app cannot read it, cannot change
/// it, and has no reason to try: it hands the string back when booking and
/// the server recognises its own work.
struct QuoteResponse: Decodable {
    let fareCents: Int
    let quote: String
    let expiresInSeconds: Int

    var dollars: Double { Double(fareCents) / 100 }
}

/// What the app posts to start a ride.
///
/// No fare, no vehicle class, no rider count: all three are inside the signed
/// quote. The app chooses which quote to redeem and nothing about what it
/// says, which is the difference between an estimate and a price.
struct CreateRide: Encodable {
    let pickup: ServerCoordinate
    let dropoff: ServerCoordinate
    let pickupName: String
    let dropoffName: String
    let quote: String
    /// When the rider wants collecting, or nil for now. A ride with a future
    /// time is held unmatched by the server until it is due.
    var scheduledFor: Date? = nil
}

/// Talks to TaxiServer over HTTP.
///
/// The simulator shares the Mac's network stack, so `localhost` here is the same
/// `localhost` the server binds to — no port forwarding, no LAN address.
struct HTTPRideService: RideService {
    var baseURL = URL(string: "http://localhost:8099")!

    /// The session token.
    ///
    /// Read from the Keychain by default rather than passed down from a view,
    /// because the Keychain is already where the token lives and threading it
    /// through six screens would create a second place for it to be stale.
    /// Every endpoint here needs one; only `/health` and the two auth routes
    /// do not, and the app never calls those from here.
    var token: String? = KeychainItem.sessionToken.read()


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

    func quote(_ request: QuoteRequest) async throws -> QuoteResponse {
        try await post(baseURL.appending(path: "v1/quotes"), body: request)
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

    func ride(id: String) async throws -> RideView {
        try await get(baseURL.appending(path: "v1/rides/\(id)"))
    }

    func rides() async throws -> [ServerRide] {
        try await get(baseURL.appending(path: "v1/rides"))
    }

    // MARK: Plumbing

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        try await perform(authorised(URLRequest(url: url)))
    }

    private func post<Body: Encodable, T: Decodable>(_ url: URL, body: Body) async throws -> T {
        var request = authorised(URLRequest(url: url))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Wire.encoder.encode(body)
        return try await perform(request)
    }

    /// Attaches the bearer token, in one place, so that adding an endpoint
    /// cannot accidentally add an unauthenticated one.
    private func authorised(_ request: URLRequest) -> URLRequest {
        var request = request
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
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
            let reason = (try? Wire.decoder.decode(ServerErrorBody.self, from: data))?.reason
                ?? "The ride service returned \(status)."
            throw RideServiceError.rejected(status: status, reason: reason)
        }
        return try Wire.decoder.decode(T.self, from: data)
    }
}

/// Answers from memory, for previews and tests.
struct StubRideService: RideService {
    var availability = ServerAvailability(nearby: 3, free: 3, nearestMetres: 115)
    var driver = ServerDriver(id: "d-003", name: "Tomás Herrera",
                              vehicle: "Honda Accord", plate: "6QMN503", rating: 4.7,
                              location: ServerCoordinate(latitude: 37.3301, longitude: -121.9012))
    var failure: RideServiceError?

    func availability(near pickup: CLLocationCoordinate2D, vehicleClass: String) async throws -> ServerAvailability {
        if let failure { throw failure }
        return availability
    }

    func quote(_ request: QuoteRequest) async throws -> QuoteResponse {
        if let failure { throw failure }
        return QuoteResponse(fareCents: 1370, quote: "stub-quote", expiresInSeconds: 120)
    }

    func createRide(_ request: CreateRide) async throws -> RideView {
        if let failure { throw failure }
        return view(state: .matched, request: request)
    }

    func ride(id: String) async throws -> RideView {
        if let failure { throw failure }
        return RideView(
            ride: ServerRide(id: id, state: .matched, driverID: driver.id,
                             fareCents: 1370, pickupName: "Diridon", dropoffName: "SJC",
                             requestedAt: .now, vehicleClass: "single", riders: 1),
            driver: driver
        )
    }

    /// Three rides, one of each shape the history screen has to lay out: a
    /// finished one, one booked for later, and one that was cancelled.
    var history: [ServerRide] = [
        ServerRide(id: "r-1", state: .completed, driverID: "d-003", fareCents: 1272,
                   pickupName: "San Jose Diridon", dropoffName: "Santana Row",
                   requestedAt: .now.addingTimeInterval(-3600),
                   vehicleClass: "single", riders: 1),
        ServerRide(id: "r-2", state: .requested, driverID: nil, fareCents: 1164,
                   pickupName: "San Jose Diridon", dropoffName: "SJC Airport",
                   requestedAt: .now.addingTimeInterval(-600),
                   vehicleClass: "single", riders: 2,
                   scheduledFor: .now.addingTimeInterval(86_400)),
        ServerRide(id: "r-3", state: .cancelled, driverID: "d-001", fareCents: 2035,
                   pickupName: "Levi's Stadium", dropoffName: "Caltrain Station",
                   requestedAt: .now.addingTimeInterval(-172_800),
                   vehicleClass: "xl", riders: 5)
    ]

    func rides() async throws -> [ServerRide] {
        if let failure { throw failure }
        return history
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
                             fareCents: 1370, pickupName: "Diridon", dropoffName: "SJC",
                             requestedAt: .now, vehicleClass: "single", riders: 1),
            driver: driver
        )
    }

    private func view(state: ServerRideState, request: CreateRide) -> RideView {
        RideView(
            ride: ServerRide(id: "stub-ride", state: state, driverID: driver.id,
                             fareCents: 1370,
                             pickupName: request.pickupName,
                             dropoffName: request.dropoffName,
                             requestedAt: .now, vehicleClass: "single", riders: 1),
            driver: driver
        )
    }
}

/// The wire format, in one place.
///
/// ISO-8601 both ways, matching the server. A date sent as a bare number — the
/// default — decodes on the other side as a moment in 2001, and nothing warns
/// you: the request succeeds and the ride is scheduled for twenty-five years
/// ago. Having one encoder here rather than one per call site is also what
/// lets a test assert on the bytes that actually go out.
enum Wire {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
