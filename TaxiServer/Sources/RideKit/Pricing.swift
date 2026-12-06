//
//  Pricing.swift
//  RideKit
//
//  What a ride costs, decided here and nowhere else.
//
//  This exists because of a hole in the old design: the app computed the fare
//  and POSTed it, and the server checked only that it was positive. Anyone with
//  curl could buy a ride across San Jose for one cent.
//
//  Moving the arithmetic here is necessary but not sufficient, because the
//  server cannot price a ride on its own. It knows the two coordinates; it does
//  not know the road distance between them, and `Coordinate.distance(to:)` is a
//  straight line — its own comment says it is for ranking drivers, not for
//  quoting fares. Only the app has the route, because only the app talked to
//  the directions API.
//
//  So the client still supplies the distance and duration, and the server
//  decides the price and signs it. See `Quote` in the server target: the app
//  gets back a fare it cannot alter and an expiry it cannot extend. That is how
//  upfront pricing works in practice — the quote, not the route, is the thing
//  that has to be trustworthy.
//

import Foundation

extension VehicleClass {
    /// What this class costs relative to `single`.
    ///
    /// Must stay in step with `RideKind.multiplier` in the app, which shows the
    /// rider an estimate before the server has quoted anything. If the two ever
    /// disagree the rider sees one number and is charged another, so the app's
    /// tests and `FareTests` here price the same journeys and expect the same
    /// cents.
    public var multiplier: Double {
        switch self {
        case .share: 0.70
        case .single: 1.00
        case .xl: 1.60
        }
    }
}

/// Fare arithmetic, in cents.
///
/// A caseless enum so it cannot be instantiated by accident.
public enum Fare {
    public static let baseDollars = 2.50
    public static let perKilometreDollars = 1.10
    public static let perMinuteDollars = 0.35
    public static let minimumDollars = 5.00

    /// The fare for one journey, in whole cents.
    ///
    /// Rounds to cents first and applies the minimum second, exactly as the app
    /// does. Clamping before rounding can land a fare a cent under the floor,
    /// which makes a test that fails about one run in a hundred.
    public static func cents(metres: Double, seconds: Double, vehicleClass: VehicleClass) -> Int {
        let kilometres = metres / 1000
        let minutes = seconds / 60
        let raw = (baseDollars
                   + perKilometreDollars * kilometres
                   + perMinuteDollars * minutes) * vehicleClass.multiplier
        let dollars = max(minimumDollars, (raw * 100).rounded() / 100)
        return Int((dollars * 100).rounded())
    }

    /// Rejects a journey the client has obviously invented.
    ///
    /// Not a security control on its own — a client that lies plausibly still
    /// gets a cheap ride, and the real fix is for the server to do its own
    /// routing. It catches the lazy attack (`metres: 0`) and the broken client,
    /// which between them are most of what you actually see.
    public static func isPlausible(metres: Double, seconds: Double) -> Bool {
        guard metres > 0, seconds > 0 else { return false }
        guard metres <= 500_000, seconds <= 86_400 else { return false }
        // Faster than 200 km/h over the whole journey is not a road trip.
        return (metres / seconds) <= 55.6
    }
}
