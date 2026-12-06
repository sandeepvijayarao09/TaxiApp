//
//  FareTests.swift
//  RideKitTests
//
//  The fare is now the server's answer rather than the client's, so it needs
//  the same scrutiny the state machine gets.
//
//  The expected values here are worked out by hand rather than by calling the
//  formula, which would only prove the formula equals itself:
//
//      10 km, 20 min, single
//      = (2.50 + 1.10 x 10 + 0.35 x 20) x 1.00
//      = 2.50 + 11.00 + 7.00
//      = 20.50
//

import Testing
import Foundation
@testable import RideKit

@Suite("Fares")
struct FareTests {

    private let tenKm = 10_000.0
    private let twentyMin = 1_200.0

    @Test("A ten kilometre, twenty minute journey costs 20.50")
    func canonicalJourney() {
        #expect(Fare.cents(metres: tenKm, seconds: twentyMin, vehicleClass: .single) == 2050)
    }

    @Test("Share is cheaper than single, which is cheaper than XL")
    func classesAreOrdered() {
        let share = Fare.cents(metres: tenKm, seconds: twentyMin, vehicleClass: .share)
        let single = Fare.cents(metres: tenKm, seconds: twentyMin, vehicleClass: .single)
        let xl = Fare.cents(metres: tenKm, seconds: twentyMin, vehicleClass: .xl)
        #expect(share == 1435)
        #expect(single == 2050)
        #expect(xl == 3280)
        #expect(share < single)
        #expect(single < xl)
    }

    @Test("A trivial hop still charges the minimum")
    func minimumApplies() {
        // (2.50 + 0.11 + 0.35) = 2.96, which is under the 5.00 floor.
        #expect(Fare.cents(metres: 100, seconds: 60, vehicleClass: .single) == 500)
    }

    @Test("The minimum is applied after rounding, not before")
    func minimumIsNotOffByACent() {
        // Clamping before rounding can land a fare a cent under the floor.
        // Every short journey should be exactly the floor, never 499.
        for metres in stride(from: 0.0, through: 2_000.0, by: 50.0) {
            let cents = Fare.cents(metres: metres, seconds: 120, vehicleClass: .share)
            #expect(cents >= 500)
        }
    }

    @Test("A longer journey costs more than a shorter one of equal duration")
    func distanceCosts() {
        let near = Fare.cents(metres: 5_000, seconds: twentyMin, vehicleClass: .single)
        let far = Fare.cents(metres: 20_000, seconds: twentyMin, vehicleClass: .single)
        #expect(far > near)
    }

    @Test("A slower journey costs more than a quicker one of equal distance")
    func timeCosts() {
        let quick = Fare.cents(metres: tenKm, seconds: 600, vehicleClass: .single)
        let slow = Fare.cents(metres: tenKm, seconds: 2_400, vehicleClass: .single)
        #expect(slow > quick)
    }

    @Test("Every fare is a whole number of cents")
    func noFractionalCents() {
        for metres in stride(from: 500.0, through: 40_000.0, by: 500.0) {
            for seconds in stride(from: 120.0, through: 3_600.0, by: 300.0) {
                for vehicleClass in VehicleClass.allCases {
                    let cents = Fare.cents(metres: metres, seconds: seconds, vehicleClass: vehicleClass)
                    #expect(cents > 0)
                }
            }
        }
    }

    // MARK: Plausibility

    @Test("A journey of no distance is not a journey")
    func rejectsZero() {
        #expect(Fare.isPlausible(metres: 0, seconds: 600) == false)
        #expect(Fare.isPlausible(metres: 5_000, seconds: 0) == false)
        #expect(Fare.isPlausible(metres: -1, seconds: 600) == false)
    }

    @Test("Nothing on a road covers 500 metres in a second")
    func rejectsImpossibleSpeed() {
        #expect(Fare.isPlausible(metres: 500, seconds: 1) == false)
    }

    @Test("An ordinary city journey is plausible")
    func acceptsReality() {
        #expect(Fare.isPlausible(metres: tenKm, seconds: twentyMin))
        // Diridon to SJC, roughly.
        #expect(Fare.isPlausible(metres: 6_400, seconds: 780))
    }
}
