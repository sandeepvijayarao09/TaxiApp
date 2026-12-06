//
//  Driver.swift
//  RideKit
//

import Foundation

/// What a car can carry. Mirrors the app's `RideKind`; the raw values are the
/// wire contract between the two, so do not rename them casually.
public enum VehicleClass: String, Codable, Sendable, CaseIterable {
    case share, single, xl

    public var seats: Int {
        switch self {
        case .share: 2
        case .single: 4
        case .xl: 6
        }
    }
}

/// A car on the road.
public struct Driver: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let vehicle: String
    public let plate: String
    public let rating: Double
    public let vehicleClass: VehicleClass
    /// Where the car is. Updated by the driver app in a real system; fixed here.
    public var location: Coordinate
    /// False while the driver is on a ride. The dispatcher only offers free cars.
    public var isAvailable: Bool

    public init(
        id: String, name: String, vehicle: String, plate: String,
        rating: Double, vehicleClass: VehicleClass,
        location: Coordinate, isAvailable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.vehicle = vehicle
        self.plate = plate
        self.rating = rating
        self.vehicleClass = vehicleClass
        self.location = location
        self.isAvailable = isAvailable
    }
}

/// The fleet the server starts with.
///
/// A real system has drivers signing on and off and reporting position every few
/// seconds. This is a fixed list around San Jose so the app has something to
/// match against, and it is the one piece of the server that is obviously fake.
public enum Fleet {
    public static let seed: [Driver] = [
        Driver(id: "d-001", name: "Marcus Webb", vehicle: "Toyota Prius", plate: "8JKL294",
               rating: 4.8, vehicleClass: .share,
               location: Coordinate(latitude: 37.3318, longitude: -121.8863)),
        Driver(id: "d-002", name: "Priya Raman", vehicle: "Toyota Prius", plate: "7XTR118",
               rating: 4.9, vehicleClass: .share,
               location: Coordinate(latitude: 37.3382, longitude: -121.8951)),
        Driver(id: "d-003", name: "Tomás Herrera", vehicle: "Honda Accord", plate: "6QMN503",
               rating: 4.7, vehicleClass: .single,
               location: Coordinate(latitude: 37.3301, longitude: -121.9012)),
        Driver(id: "d-004", name: "Anna Kowalski", vehicle: "Honda Accord", plate: "9BVD762",
               rating: 5.0, vehicleClass: .single,
               location: Coordinate(latitude: 37.3447, longitude: -121.8830)),
        Driver(id: "d-005", name: "Dani Okafor", vehicle: "Toyota Camry", plate: "4HRT880",
               rating: 4.6, vehicleClass: .single,
               location: Coordinate(latitude: 37.3225, longitude: -121.8901)),
        Driver(id: "d-006", name: "Sofia Lind", vehicle: "Chevrolet Suburban", plate: "2PLM641",
               rating: 4.9, vehicleClass: .xl,
               location: Coordinate(latitude: 37.3355, longitude: -121.9105)),
        Driver(id: "d-007", name: "Ray Mathews", vehicle: "Chevrolet Suburban", plate: "5WQZ337",
               rating: 4.5, vehicleClass: .xl,
               location: Coordinate(latitude: 37.3509, longitude: -121.8774))
    ]
}
