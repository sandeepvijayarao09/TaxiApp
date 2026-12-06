//
//  Models.swift
//  TaxiApp
//
//  Plain data and arithmetic. This file deliberately imports neither SwiftUI nor
//  MapKit: everything here runs in a test process in milliseconds, with no
//  simulator and no network. If you ever need a third import, that is the signal
//  the type you are adding belongs somewhere else.
//

import Foundation
import CoreLocation

// MARK: - Route

/// One instruction along the driving route, as returned by the directions API.
struct RouteStep: Identifiable, Hashable {
    let id = UUID()
    /// Localised text, e.g. "Turn right onto Coleman Ave".
    let instruction: String
    /// Length of this step in metres.
    let meters: CLLocationDistance
}

/// A real journey, as measured by the directions API — never estimated locally.
struct Trip {
    let start: CLLocationCoordinate2D
    let end: CLLocationCoordinate2D
    /// Overall driving distance in metres.
    let meters: CLLocationDistance
    /// Expected driving time in seconds, traffic included.
    let seconds: TimeInterval
    /// Turn-by-turn instructions. Drives the "next turn" banner on the ride screen.
    let steps: [RouteStep]
    /// The route's geometry, flattened for drawing. Empty if the API returned none.
    let shape: [CLLocationCoordinate2D]

    var kilometres: Double { meters / 1000 }
    var minutes: Double { seconds / 60 }
}

// MARK: - Products

/// The three things a rider can book. Values live in the type, not in a table
/// somewhere else, so adding a fourth product is a single `case` plus five lines.
enum RideKind: String, CaseIterable, Identifiable {
    case share, single, xl

    var id: String { rawValue }

    var name: String {
        switch self {
        case .share: "Share"
        case .single: "Single"
        case .xl: "XL"
        }
    }

    var icon: String {
        switch self {
        case .share: "person.2.fill"
        case .single: "car.fill"
        case .xl: "car.2.fill"
        }
    }

    var seats: Int {
        switch self {
        case .share: 2
        case .single: 4
        case .xl: 6
        }
    }

    var multiplier: Double {
        switch self {
        case .share: 0.70
        case .single: 1.00
        case .xl: 1.60
        }
    }

    /// Minutes until a driver reaches the rider.
    ///
    /// Hardcoded on purpose: this depends on where the drivers are, and there is no
    /// dispatch service behind this app. It is simulated, unlike distance and
    /// duration, which come from the directions API.
    var pickupMinutes: Int {
        switch self {
        case .share: 6
        case .single: 3
        case .xl: 8
        }
    }

}

/// Fare arithmetic. A caseless enum so it cannot be instantiated by accident.
enum Fare {
    static let base = 2.50
    static let perKilometre = 1.10
    static let perMinute = 0.35
    static let minimum = 5.00

    /// The fare for one ride type on one trip, in dollars.
    ///
    /// Rounds to cents first and applies the minimum second. Clamping before
    /// rounding can drop a fare a cent below the floor and produces a test that
    /// fails about one run in a hundred.
    static func price(for kind: RideKind, on trip: Trip) -> Double {
        let raw = (base + perKilometre * trip.kilometres + perMinute * trip.minutes) * kind.multiplier
        return max(minimum, (raw * 100).rounded() / 100)
    }
}

/// One row in the ride picker: a product priced for the journey in hand.
struct RideOption: Identifiable, Hashable {
    let kind: RideKind
    let price: Double

    /// Stable across rebuilds. A stored `UUID()` would mint a fresh identity every
    /// time the list is recomputed, which silently breaks selection.
    var id: String { kind.rawValue }

    var name: String { kind.name }
    var icon: String { kind.icon }
    var seats: Int { kind.seats }
    var pickupMinutes: Int { kind.pickupMinutes }

    /// Every product, priced for this trip, in menu order.
    static func all(for trip: Trip) -> [RideOption] {
        RideKind.allCases.map { RideOption(kind: $0, price: Fare.price(for: $0, on: trip)) }
    }
}

