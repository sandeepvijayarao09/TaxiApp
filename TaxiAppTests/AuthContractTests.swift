//
//  AuthContractTests.swift
//  TaxiAppTests
//
//  The app and the server are separate packages with hand-copied wire types,
//  so nothing but a test stops them drifting apart. These check the two
//  properties that would be expensive to discover at runtime: that the app no
//  longer sends a fare, and that the fare it displays is the one the server
//  would have calculated.
//

import Testing
import Foundation
import CoreLocation
@testable import TaxiApp

@Suite("Wire contract")
struct AuthContractTests {

    /// Encodes with the app's own encoder, not a fresh one, so that these
    /// tests describe the bytes that really leave the device.
    private func json<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try Wire.encoder.encode(value)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("Booking a ride sends a quote and never a price")
    func createRideCarriesNoFare() throws {
        let body = try json(CreateRide(
            pickup: ServerCoordinate(CLLocationCoordinate2D(latitude: 37.3, longitude: -121.9)),
            dropoff: ServerCoordinate(CLLocationCoordinate2D(latitude: 37.4, longitude: -121.9)),
            pickupName: "Diridon", dropoffName: "SJC", quote: "signed.quote"
        ))

        // The point of the whole exercise. If any of these three ever comes
        // back, the client is choosing its own fare again.
        #expect(body["fareCents"] == nil)
        #expect(body["vehicleClass"] == nil)
        #expect(body["riders"] == nil)
        #expect(body["quote"] as? String == "signed.quote")

        // Absent, not null: a ride for now says nothing about a time.
        #expect(body["scheduledFor"] == nil)
    }

    @Test("A ride booked for later sends the time as ISO-8601")
    func scheduledRideSendsAnISO8601Date() throws {
        // 2026-12-08T18:30:00Z. A bare number here is the bug this guards: the
        // server reads it as a moment in 2001 and holds the ride for ever.
        let when = Date(timeIntervalSince1970: 1_796_754_600)
        let body = try json(CreateRide(
            pickup: ServerCoordinate(CLLocationCoordinate2D(latitude: 37.3, longitude: -121.9)),
            dropoff: ServerCoordinate(CLLocationCoordinate2D(latitude: 37.4, longitude: -121.9)),
            pickupName: "Diridon", dropoffName: "SJC", quote: "signed.quote",
            scheduledFor: when
        ))

        #expect(body["scheduledFor"] as? String == "2026-12-08T18:30:00Z")
    }

    @Test("A quote request sends the route, in the units the server expects")
    func quoteRequestShape() throws {
        let body = try json(QuoteRequest(
            pickup: ServerCoordinate(CLLocationCoordinate2D(latitude: 37.3, longitude: -121.9)),
            dropoff: ServerCoordinate(CLLocationCoordinate2D(latitude: 37.4, longitude: -121.9)),
            metres: 10_000, seconds: 1_200, vehicleClass: "single", riders: 2
        ))

        // Metres and seconds, not kilometres and minutes. The server divides;
        // if the app divides too, every fare is 60x wrong in the cheap
        // direction and the tests that only check ordering would not notice.
        #expect(body["metres"] as? Double == 10_000)
        #expect(body["seconds"] as? Double == 1_200)
        #expect(body["vehicleClass"] as? String == "single")
        #expect(body["riders"] as? Int == 2)
        #expect(body["fareCents"] == nil)
    }

    @Test("The app's estimate matches what the server charges")
    func estimateAgreesWithServer() {
        // The server's formula, in RideKit/Pricing.swift, worked by hand:
        //   10 km, 20 min, single = (2.50 + 11.00 + 7.00) x 1.00 = 20.50
        //   share x0.70 = 14.35, xl x1.60 = 32.80
        //
        // If these two drift, the rider is quoted one number on the results
        // screen and charged another a tap later. That is the bug this suite
        // exists to prevent, and it cannot be caught by either side alone.
        let trip = Trip(
            start: CLLocationCoordinate2D(latitude: 37.3, longitude: -121.9),
            end: CLLocationCoordinate2D(latitude: 37.4, longitude: -121.9),
            meters: 10_000, seconds: 1_200, steps: [], shape: []
        )
        let expected: [RideKind: Int] = [.share: 1435, .single: 2050, .xl: 3280]
        for (kind, cents) in expected {
            let appCents = Int((Fare.price(for: kind, on: trip) * 100).rounded())
            #expect(appCents == cents, "\(kind.rawValue) priced \(appCents), server says \(cents)")
        }
    }

    @Test("A 401 is recognised as something the rider must fix by signing in")
    func unauthorizedIsDistinct() {
        #expect(RideServiceError.rejected(status: 401, reason: "no").isUnauthorized)
        #expect(RideServiceError.rejected(status: 409, reason: "no").isUnauthorized == false)
        #expect(RideServiceError.offline.isUnauthorized == false)
    }
}
