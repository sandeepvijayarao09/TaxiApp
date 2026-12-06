//
//  Dispatcher.swift
//  RideKit
//
//  Matching. Uber's version weighs supply, demand, surge, driver acceptance
//  history and predicted traffic. This one picks the closest free car of the
//  right class, which is the same shape of decision with the clever parts taken
//  out — and, unlike the clever parts, it is easy to prove correct.
//

import Foundation

/// What the rider sees before a car is assigned.
public struct Availability: Codable, Sendable, Equatable {
    public let nearby: Int
    public let free: Int
    public let nearestMetres: Double?

    public init(nearby: Int, free: Int, nearestMetres: Double?) {
        self.nearby = nearby
        self.free = free
        self.nearestMetres = nearestMetres
    }
}

public enum Dispatcher {

    /// How far away a car can be and still count as "nearby".
    public static let searchRadiusMetres = 5_000.0

    /// The closest free car of the requested class, or nil when there is none.
    ///
    /// Ranking is by straight-line distance. That is wrong near a river and right
    /// nearly everywhere else, and it avoids a routing call per candidate driver.
    public static func match(
        for pickup: Coordinate,
        vehicleClass: VehicleClass,
        among drivers: [Driver]
    ) -> Driver? {
        drivers
            .filter { $0.isAvailable && $0.vehicleClass == vehicleClass }
            .min { $0.location.distance(to: pickup) < $1.location.distance(to: pickup) }
    }

    /// Counts for the "finding a driver" screen.
    public static func availability(
        near pickup: Coordinate,
        vehicleClass: VehicleClass,
        among drivers: [Driver]
    ) -> Availability {
        let ofClass = drivers.filter { $0.vehicleClass == vehicleClass }
        let withinRadius = ofClass.filter {
            $0.location.distance(to: pickup) <= searchRadiusMetres
        }
        let free = withinRadius.filter(\.isAvailable)
        let nearest = free
            .map { $0.location.distance(to: pickup) }
            .min()

        return Availability(
            nearby: withinRadius.count,
            free: free.count,
            nearestMetres: nearest.map { ($0 * 10).rounded() / 10 }
        )
    }
}
