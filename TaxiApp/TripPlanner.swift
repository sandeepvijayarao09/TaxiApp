//
//  TripPlanner.swift
//  TaxiApp
//
//  The only file in the app that talks to MapKit. Everything above it depends on
//  the `TripPlanner` protocol, so the screens can be driven by a stub in previews
//  and tests without a network.
//

import Foundation
import MapKit

/// Why a journey could not be planned. The messages are written for a rider, not
/// for a log file — they are shown on screen verbatim.
enum TripError: LocalizedError, Equatable {
    case placeNotFound(String)
    case noRoute

    var errorDescription: String? {
        switch self {
        case .placeNotFound(let query):
            "Couldn't find \"\(query)\". Try a fuller address."
        case .noRoute:
            "No driving route between those two places."
        }
    }
}

/// Turns two place names into a measured journey.
protocol TripPlanner: Sendable {
    func plan(from start: String, to destination: String) async throws -> Trip
}

// MARK: - The real thing

/// Geocodes both endpoints with `MKLocalSearch`, then asks `MKDirections` for a
/// driving route. Both are live network calls to Apple's servers.
struct MapKitTripPlanner: TripPlanner {

    func plan(from start: String, to destination: String) async throws -> Trip {
        let source = try await place(matching: start)
        let target = try await place(matching: destination)

        let request = MKDirections.Request()
        request.source = source
        request.destination = target
        request.transportType = .automobile

        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { throw TripError.noRoute }

        return Trip(
            start: source.location.coordinate,
            end: target.location.coordinate,
            meters: route.distance,
            seconds: route.expectedTravelTime,
            steps: route.steps
                .filter { !$0.instructions.isEmpty }
                .map { RouteStep(instruction: $0.instructions, meters: $0.distance) },
            shape: route.polyline.coordinates
        )
    }

    /// Resolves free text to a single map item, taking the best match.
    ///
    /// Note `MKLocalSearch.Request` — the old `MKLocalSearchRequest` spelling is a
    /// hard compile error, not a deprecation.
    private func place(matching query: String) async throws -> MKMapItem {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let response = try await MKLocalSearch(request: request).start()
        guard let item = response.mapItems.first else {
            throw TripError.placeNotFound(query)
        }
        return item
    }
}

extension MKPolyline {
    /// The polyline's points as plain coordinates, so the model layer never has to
    /// import MapKit to draw a route.
    var coordinates: [CLLocationCoordinate2D] {
        var points = [CLLocationCoordinate2D](
            repeating: CLLocationCoordinate2D(), count: pointCount
        )
        getCoordinates(&points, range: NSRange(location: 0, length: pointCount))
        return points
    }
}

// MARK: - The fake

/// A planner that answers instantly from memory.
///
/// This is what makes previews open without a spinner and tests run without a
/// network. Six lines, and the most useful type in the file.
struct StubTripPlanner: TripPlanner {
    var trip = Trip.sample
    var failure: TripError?

    func plan(from start: String, to destination: String) async throws -> Trip {
        if let failure { throw failure }
        return trip
    }
}

extension Trip {
    /// San Jose Diridon Station to SJC Airport, roughly. Fixed figures so that a
    /// preview or a test never depends on what Apple's servers say today.
    static let sample = Trip(
        start: CLLocationCoordinate2D(latitude: 37.3297, longitude: -121.9024),
        end: CLLocationCoordinate2D(latitude: 37.3639, longitude: -121.9289),
        meters: 11_200,
        seconds: 1_080,
        steps: [
            RouteStep(instruction: "Head north on Cahill St", meters: 300),
            RouteStep(instruction: "Turn right onto W Santa Clara St", meters: 1_200),
            RouteStep(instruction: "Take the ramp onto CA-87 N", meters: 6_500),
            RouteStep(instruction: "Exit toward Airport Blvd", meters: 2_100),
            RouteStep(instruction: "Arrive at Terminal B", meters: 1_100)
        ],
        shape: [
            CLLocationCoordinate2D(latitude: 37.3297, longitude: -121.9024),
            CLLocationCoordinate2D(latitude: 37.3400, longitude: -121.9050),
            CLLocationCoordinate2D(latitude: 37.3520, longitude: -121.9180),
            CLLocationCoordinate2D(latitude: 37.3639, longitude: -121.9289)
        ]
    )
}
