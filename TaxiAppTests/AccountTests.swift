//
//  AccountTests.swift
//  TaxiAppTests
//
//  The account screen shows two things it did not before: when the account was
//  opened, which comes from the server, and the preferred payment method,
//  which does not come from the server at all. Both have a way of going wrong
//  quietly — a date that fails to decode leaves a blank line, and a preference
//  that is not written leaves the rider choosing Apple Pay every single time.
//

import Testing
import Foundation
@testable import TaxiApp

@Suite("Account")
struct AccountTests {

    // MARK: memberSince on the wire

    @Test("A session response carries the join date")
    func memberSinceDecodes() throws {
        let json = """
        {"token":"t","expiresInSeconds":86400,"accountID":"acct_1",
         "email":"rider@example.com","memberSince":"2026-12-08T18:30:00Z"}
        """.data(using: .utf8)!

        let response = try Wire.decoder.decode(SessionResponse.self, from: json)

        #expect(response.email == "rider@example.com")
        #expect(response.memberSince == Date(timeIntervalSince1970: 1_796_754_600))
    }

    /// The reason the field is optional, stated as a test: an app built
    /// against the new server must still sign in against the old one.
    @Test("A response from a server that predates the field still decodes")
    func memberSinceMayBeAbsent() throws {
        let json = """
        {"token":"t","expiresInSeconds":86400,"accountID":"acct_1",
         "email":"rider@example.com"}
        """.data(using: .utf8)!

        let response = try Wire.decoder.decode(SessionResponse.self, from: json)

        #expect(response.memberSince == nil)
    }

    // MARK: What the session remembers

    @MainActor
    @Test("Signing in keeps the join date, signing out drops it")
    func sessionHoldsMemberSince() {
        let joined = Date(timeIntervalSince1970: 1_780_000_000)
        let session = Session()

        session.begin(SessionResponse(token: "t", expiresInSeconds: 86_400,
                                      accountID: "acct_1",
                                      email: "rider@example.com",
                                      memberSince: joined))

        #expect(session.memberSince == joined)

        session.signOut()

        // Not merely tidiness: the next rider to sign in on this phone must
        // not be shown the last one's join date for the moment before the
        // server answers.
        #expect(session.memberSince == nil)
        #expect(session.email == nil)
    }
}

/// Serialized, and restoring what it found: these touch the real
/// `UserDefaults`, because the point of the preference is that it outlives the
/// object holding it, and a mock would test the mock.
@Suite("Payment preference", .serialized)
struct PaymentPreferenceTests {
    private let key = "defaultPaymentMethod"

    @Test("A new booking starts on Card")
    func defaultsToCard() {
        let saved = UserDefaults.standard.string(forKey: key)
        defer { restore(saved) }

        UserDefaults.standard.removeObject(forKey: key)
        #expect(Booking().payment == .card)
    }

    @Test("The choice outlives the booking that made it")
    func choiceIsRemembered() {
        let saved = UserDefaults.standard.string(forKey: key)
        defer { restore(saved) }

        let first = Booking()
        first.payment = .applePay

        #expect(Booking().payment == .applePay)
    }

    @Test("Starting a new booking does not forget it")
    func resetKeepsTheChoice() {
        let saved = UserDefaults.standard.string(forKey: key)
        defer { restore(saved) }

        let booking = Booking()
        booking.payment = .applePay
        booking.reset()

        #expect(booking.payment == .applePay)
    }

    @Test("A stored value the app no longer offers falls back to Card")
    func unknownStoredValueIsIgnored() {
        let saved = UserDefaults.standard.string(forKey: key)
        defer { restore(saved) }

        // "Cash" was a real option once. A phone that still has it stored
        // must not end up with no payment method at all.
        UserDefaults.standard.set("Cash", forKey: key)
        #expect(Booking().payment == .card)
    }

    private func restore(_ value: String?) {
        if let value {
            UserDefaults.standard.set(value, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
