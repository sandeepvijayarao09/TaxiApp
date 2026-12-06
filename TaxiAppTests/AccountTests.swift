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
import UIKit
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

    @Test("A name on the wire is read, and so is its absence")
    func displayNameDecodes() throws {
        let named = """
        {"token":"t","expiresInSeconds":86400,"accountID":"acct_1",
         "email":"rider@example.com","displayName":"Sandeep V",
         "memberSince":"2026-12-08T18:30:00Z"}
        """.data(using: .utf8)!
        #expect(try Wire.decoder.decode(SessionResponse.self, from: named).displayName == "Sandeep V")

        let anonymous = """
        {"token":"t","expiresInSeconds":86400,"accountID":"acct_1",
         "email":"rider@example.com","memberSince":"2026-12-08T18:30:00Z"}
        """.data(using: .utf8)!
        #expect(try Wire.decoder.decode(SessionResponse.self, from: anonymous).displayName == nil)
    }

    // MARK: The letter in the circle

    @MainActor
    @Test("The initial comes from the name, then the email")
    func initialPrefersTheName() {
        #expect(ProfilePage.initial(name: "Sandeep", email: "rider@example.com") == "S")
        #expect(ProfilePage.initial(name: nil, email: "rider@example.com") == "R")
        #expect(ProfilePage.initial(name: "", email: "rider@example.com") == "R")
        // A name of nothing but spaces is not a name.
        #expect(ProfilePage.initial(name: "   ", email: "rider@example.com") == "R")
        #expect(ProfilePage.initial(name: nil, email: nil) == "?")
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
                                      displayName: "Sandeep",
                                      memberSince: joined))

        #expect(session.memberSince == joined)
        #expect(session.displayName == "Sandeep")

        session.signOut()

        // Not merely tidiness: the next rider to sign in on this phone must
        // not be shown the last one's join date for the moment before the
        // server answers.
        #expect(session.memberSince == nil)
        #expect(session.email == nil)
        #expect(session.displayName == nil)
    }

    /// Clearing a name has to reach the session, not just the server. The
    /// obvious bug here is an `if let` that only ever assigns a new name and
    /// leaves the old one on screen after it has been deleted.
    @MainActor
    @Test("Clearing the name clears it here too")
    func adoptingAnEmptyNameForgetsTheOldOne() async throws {
        let session = Session()
        session.begin(SessionResponse(token: "t", expiresInSeconds: 86_400,
                                      accountID: "acct_1",
                                      email: "rider@example.com",
                                      displayName: "Sandeep",
                                      memberSince: .now))

        let cleared = try await StubAuthService().rename(to: nil, token: "t")
        session.adopt(cleared)

        #expect(session.displayName == nil)
        #expect(session.token == "t")      // still signed in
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

/// Real files, in a temporary directory of their own: the point of the store
/// is that the photo outlives the process, so a mock filesystem would prove
/// nothing — but the app's own photo is not the tests' to delete.
@Suite("Profile picture")
@MainActor
struct ProfilePictureTests {

    private func store() -> ProfilePicture {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        return ProfilePicture(directory: directory)
    }

    /// A 2×2 image, encoded the way the picker would hand one over.
    private func sampleJPEG() -> Data {
        let size = CGSize(width: 2, height: 2)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return image.jpegData(compressionQuality: 1)!
    }

    @Test("A saved photo is there, and a cleared one is gone")
    func savesAndClears() throws {
        let picture = store()

        try picture.save(sampleJPEG())
        #expect(picture.image != nil)

        picture.clear()
        #expect(picture.image == nil)

        // And gone from disk, not just from memory: a store that forgot only
        // the property would hand the photo back on the next launch.
        #expect(ProfilePicture(directory: picture.directory).image == nil)
    }

    @Test("Something that isn't an image is refused, not stored")
    func refusesRubbish() {
        let picture = store()

        #expect(throws: ProfilePicture.PictureError.self) {
            try picture.save(Data("this is not a photograph".utf8))
        }
        #expect(picture.image == nil)
    }

    @Test("A large photo is shrunk before it is stored")
    func shrinksBigPhotos() throws {
        let picture = store()

        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000)).image { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        try picture.save(big.jpegData(compressionQuality: 1)!)

        let stored = try #require(picture.image)
        #expect(max(stored.size.width, stored.size.height) == 512)
        // 3:2 going in, 3:2 coming out.
        #expect(abs(stored.size.width / stored.size.height - 1.5) < 0.01)
    }
}
