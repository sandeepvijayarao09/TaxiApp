//
//  Geo.swift
//  RideKit
//
//  Just enough geography to pick the closest car. No CoreLocation: this package
//  builds on Linux too, which is where a server would actually run.
//

import Foundation

/// A point on the earth, in degrees.
public struct Coordinate: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Great-circle distance in metres.
    ///
    /// The haversine formula. Accurate to about 0.5 % — far better than this app
    /// needs, and it costs nothing. Real dispatch uses road distance, which needs
    /// a routing engine; this is for ranking drivers, not for quoting fares.
    public func distance(to other: Coordinate) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let deltaLat = (other.latitude - latitude) * .pi / 180
        let deltaLon = (other.longitude - longitude) * .pi / 180

        let a = sin(deltaLat / 2) * sin(deltaLat / 2)
            + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
        return earthRadius * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}
