//
//  Booking.swift
//  TaxiApp
//
//  One object holding everything the rider has chosen, shared by every screen.
//
//  Before this existed, `scheduleLater` was declared twice — once in ContentView
//  and once in SearchView — as two independent `@State`s, so choosing "Schedule
//  later" on the home screen had no effect on the search screen. State that more
//  than one screen reads does not belong in a view.
//

import Foundation
import SwiftUI

/// What the rider says they will pay with.
///
/// A label and nothing more: no payment is taken anywhere in this project, and
/// the server never sees this choice. Cash used to be here and is gone, because
/// cash is not a thing an app can offer and then do nothing about — it is a
/// handover between two people, with a fare to agree, change to find and a
/// driver who has to accept it, none of which exists here.
enum PaymentMethod: String, CaseIterable, Identifiable {
    case card = "Card"
    case applePay = "Apple Pay"

    var id: String { rawValue }
}

/// Every screen in the booking flow, in the order the rider meets them.
enum Route: Hashable {
    case search
    case results
    case confirmation
    case driverSearch
    case driverComing
    case ride
    case history
    case account
    case profile
    case payment
    case help
    case lifecycle
}

/// The rider's booking as it is assembled, screen by screen.
///
/// `@Observable` rather than a pile of `@State`: SwiftUI tracks exactly the
/// properties each view reads, and there is one copy of the truth.
@Observable
final class Booking {
    // Chosen on the search screen
    var start = "San Jose Diridon Station"
    var destination = ""
    var riders = 1
    var scheduleLater = false
    var pickupTime = Date()

    // Measured by the directions API
    var trip: Trip?

    // Chosen on the results screen
    var selected: RideOption?

    /// How the rider says they will pay, remembered between launches.
    ///
    /// A preference, not part of this booking: choosing Apple Pay once and
    /// being handed Card again tomorrow is the kind of small forgetfulness
    /// that makes an app feel unfinished. It survives ``reset()`` for the
    /// same reason.
    var payment: PaymentMethod = .card {
        didSet { UserDefaults.standard.set(payment.rawValue, forKey: Self.paymentKey) }
    }

    private static let paymentKey = "defaultPaymentMethod"

    init() {
        // Assigning in init does not fire `didSet`, so this reads the stored
        // value without immediately writing it back.
        if let stored = UserDefaults.standard.string(forKey: Self.paymentKey),
           let method = PaymentMethod(rawValue: stored) {
            payment = method
        }
    }

    // Owned by the dispatch server, not by this app. The app asks; the server
    // decides. `serverState` is the server's answer, never set locally.
    /// What the server said this ride costs, in cents.
    ///
    /// Distinct from `selected?.price`, which is the app's own estimate shown
    /// before anything was booked. This one is the number the rider is
    /// actually charged, and it comes back signed.
    var quotedFareCents: Int?
    var serverRideID: String?
    var serverDriver: ServerDriver?
    var serverState: ServerRideState?
    var availability: ServerAvailability?

    /// True when the rider has given enough for a route to be planned.
    var canSearch: Bool {
        !start.trimmingCharacters(in: .whitespaces).isEmpty
            && !destination.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// When the car is expected to reach the rider.
    var pickupETA: Date? {
        guard let selected else { return nil }
        let from = scheduleLater ? pickupTime : Date()
        return from.addingTimeInterval(TimeInterval(selected.pickupMinutes * 60))
    }

    /// When the rider is expected to arrive, pickup wait included.
    var dropoffETA: Date? {
        guard let trip, let pickupETA else { return nil }
        return pickupETA.addingTimeInterval(trip.seconds)
    }

    func reset() {
        destination = ""
        trip = nil
        selected = nil
        serverRideID = nil
        serverDriver = nil
        serverState = nil
        availability = nil
        scheduleLater = false
        riders = 1
    }
}

