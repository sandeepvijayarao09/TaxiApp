//
//  Auth.swift
//  TaxiServer
//
//  Accounts, passwords, and the two kinds of signed token this server issues.
//
//  Both tokens come out of the same signer, which is the point of putting them
//  in one file: a session token says "this is who you are" and a quote token
//  says "this is what I promised to charge you", and neither is anything more
//  than a payload the server will refuse to believe unless it recognises its
//  own signature on it.
//
//  Scope, stated plainly because the gap between this and a real identity
//  system is where the interesting work is:
//
//    - Accounts live in memory and die with the process, like everything else
//      in this server.
//    - No email verification, no password reset, no MFA, no lockout, no rate
//      limiting. A real service needs all five, and the first one you reach
//      for under attack is the rate limiter.
//    - Tokens cannot be revoked before they expire. Revocation needs a
//      denylist or short tokens plus refresh, and both need storage.
//    - One signing key, no rotation. Rotation means accepting the previous key
//      for a window while only ever signing with the current one.
//

import Foundation
import Vapor
import RideKit

// MARK: - Accounts

/// A rider. The password is never stored, only its bcrypt hash.
struct Account: Codable, Sendable {
    let id: String
    let email: String
    /// What the rider would like to be called, if they have said.
    ///
    /// Optional, and nothing depends on it: an account is identified by its
    /// email and its id, and a name is a courtesy. Not collected at sign-up
    /// either — a registration form that demands a real name before it will
    /// let you book a taxi is asking for something it does not need.
    var displayName: String?
    /// Bcrypt output: salt and cost live inside the string, so there is no
    /// separate salt column to forget to populate.
    let passwordHash: String
    let createdAt: Date
}

/// What the caller is told when registration or login fails.
///
/// Deliberately vague at the boundary: ``AuthError/badCredentials`` is returned
/// for both "no such account" and "wrong password", because telling the two
/// apart hands an attacker a way to enumerate which email addresses exist.
enum AuthError: Error, AbortError {
    case emailTaken
    case badCredentials
    case weakPassword(String)
    case malformedEmail
    case badName(String)

    var status: HTTPResponseStatus {
        switch self {
        case .emailTaken: .conflict
        case .badCredentials: .unauthorized
        case .weakPassword, .malformedEmail, .badName: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .emailTaken: "that email is already registered"
        case .badCredentials: "email or password is wrong"
        case .weakPassword(let why): why
        case .malformedEmail: "that does not look like an email address"
        case .badName(let why): why
        }
    }
}

/// The account store. An actor for the same reason ``Store`` is one: two
/// requests registering the same address at the same moment must not both win.
actor Accounts {
    private var byEmail: [String: Account] = [:]
    private var byID: [String: Account] = [:]

    /// Lowercased and trimmed, so `Sam@Example.com ` and `sam@example.com` are
    /// one account rather than two.
    private func normalise(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func register(email rawEmail: String, password: String) throws -> Account {
        let email = normalise(rawEmail)
        guard email.contains("@"), email.count >= 6, !email.hasPrefix("@"), !email.hasSuffix("@") else {
            throw AuthError.malformedEmail
        }
        // A length floor and nothing else. Composition rules ("one capital, one
        // symbol") push people towards `Password1!` and are no longer
        // recommended by NIST; length is what actually helps.
        guard password.count >= 10 else {
            throw AuthError.weakPassword("password must be at least 10 characters")
        }
        guard password.count <= 256 else {
            throw AuthError.weakPassword("password must be at most 256 characters")
        }
        guard byEmail[email] == nil else { throw AuthError.emailTaken }

        let account = Account(
            id: "acct_" + UUID().uuidString,
            email: email,
            displayName: nil,
            passwordHash: try Bcrypt.hash(password),
            createdAt: Date()
        )
        byEmail[email] = account
        byID[account.id] = account
        return account
    }

    func authenticate(email rawEmail: String, password: String) throws -> Account {
        let email = normalise(rawEmail)
        guard let account = byEmail[email] else {
            // Hash anyway. Returning early on an unknown address makes the
            // "no such user" path measurably faster than the "wrong password"
            // path, and that timing difference is itself an enumeration oracle.
            _ = try? Bcrypt.verify(password, created: Self.decoyHash)
            throw AuthError.badCredentials
        }
        guard (try? Bcrypt.verify(password, created: account.passwordHash)) == true else {
            throw AuthError.badCredentials
        }
        return account
    }

    func account(id: String) -> Account? { byID[id] }

    /// Sets, or clears, what an account is called.
    ///
    /// Blank clears it rather than failing: the rider who typed a name and
    /// wants it gone needs a way to say so, and an empty field is how people
    /// say it. The cap is on characters rather than bytes, because a name in
    /// an alphabet that costs three bytes a letter is not a longer name.
    func rename(id: String, to raw: String?) throws -> Account {
        guard var account = byID[id] else { throw AuthError.badCredentials }

        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name: String?
        if trimmed.isEmpty {
            name = nil
        } else {
            guard trimmed.count <= 60 else {
                throw AuthError.badName("a name must be 60 characters or fewer")
            }
            // Newlines and control characters have no business in a name and
            // every business in a log-injection or a broken layout.
            guard !trimmed.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0)
            }) else {
                throw AuthError.badName("a name cannot contain line breaks")
            }
            name = trimmed
        }

        account.displayName = name
        // Both indexes hold copies of the struct, so both have to be told.
        byID[account.id] = account
        byEmail[account.email] = account
        return account
    }

    func count() -> Int { byID.count }

    /// A real bcrypt hash of a value nobody will guess, used only to spend the
    /// same time on an unknown address as on a known one.
    private static let decoyHash: String =
        (try? Bcrypt.hash("decoy-" + UUID().uuidString)) ?? ""
}

// MARK: - Signing

/// Signs and verifies the server's own tokens.
///
/// HMAC-SHA256 over a JSON payload, which is a JWT in all but encoding. It is
/// written out rather than pulled in because adding a JWT library to make two
/// token types is more dependency than the problem deserves, and because the
/// part worth understanding — sign the payload, compare in constant time,
/// never trust an unverified claim — is six lines, not a package.
///
/// A real deployment should use JWT anyway, for the ecosystem: key rotation,
/// introspection endpoints and every other service already knowing how to read
/// one.
struct Signer: Sendable {
    private let key: SymmetricKey

    init(secret: String) {
        self.key = SymmetricKey(data: Data(secret.utf8))
    }

    /// Reads the signing secret from the environment, or makes an ephemeral
    /// one and says so.
    ///
    /// Generating a key rather than falling back to a default is deliberate: a
    /// hardcoded development secret is the single most reliable way for a
    /// signing key to reach production. The cost is that a restart invalidates
    /// every token, which is loud, local and harmless.
    static func fromEnvironment(logger: Logger) -> Signer {
        if let secret = Environment.get("TAXI_TOKEN_SECRET"), secret.count >= 32 {
            return Signer(secret: secret)
        }
        if let short = Environment.get("TAXI_TOKEN_SECRET"), short.count < 32 {
            logger.warning("TAXI_TOKEN_SECRET is shorter than 32 characters; ignoring it")
        }
        logger.warning("""
            No TAXI_TOKEN_SECRET set. Signing with a key generated at boot, so \
            every token stops working when this process restarts. Fine for a \
            laptop; set the variable anywhere else.
            """)
        return Signer(secret: UUID().uuidString + UUID().uuidString)
    }

    enum Purpose: String, Codable, Sendable {
        case session
        case quote
    }

    enum Failure: Error, AbortError {
        case malformed
        case badSignature
        case expired
        case wrongPurpose

        var status: HTTPResponseStatus {
            // A quote presented as a session token is a 401 like the rest: the
            // caller has no valid credential for what they are attempting.
            .unauthorized
        }

        var reason: String {
            switch self {
            case .malformed: "malformed token"
            case .badSignature: "token signature does not verify"
            case .expired: "token has expired"
            case .wrongPurpose: "token is not valid for this"
            }
        }
    }

    private struct Envelope<Claims: Codable>: Codable {
        let purpose: Purpose
        let expiresAt: Double
        let claims: Claims
    }

    func sign<Claims: Codable>(_ claims: Claims, purpose: Purpose, lifetime: TimeInterval) throws -> String {
        let envelope = Envelope(
            purpose: purpose,
            expiresAt: Date().addingTimeInterval(lifetime).timeIntervalSince1970,
            claims: claims
        )
        let body = try JSONEncoder().encode(envelope)
        let mac = HMAC<SHA256>.authenticationCode(for: body, using: key)
        return Self.base64url(body) + "." + Self.base64url(Data(mac))
    }

    func verify<Claims: Codable>(_ token: String, purpose: Purpose, as: Claims.Type) throws -> Claims {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let body = Self.unbase64url(String(parts[0])),
              let mac = Self.unbase64url(String(parts[1]))
        else { throw Failure.malformed }

        // Constant time, via the library. A plain `==` on the two Data values
        // leaks how many leading bytes matched, which is enough to forge a
        // signature a byte at a time given enough attempts.
        guard HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: body, using: key) else {
            throw Failure.badSignature
        }

        // Only now is it safe to look at what the payload says.
        guard let envelope = try? JSONDecoder().decode(Envelope<Claims>.self, from: body) else {
            throw Failure.malformed
        }
        guard envelope.purpose == purpose else { throw Failure.wrongPurpose }
        guard envelope.expiresAt > Date().timeIntervalSince1970 else { throw Failure.expired }
        return envelope.claims
    }

    // Base64url: the standard alphabet's `+` and `/` are not safe in a URL or
    // a header, and the `=` padding is noise.
    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func unbase64url(_ string: String) -> Data? {
        var s = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}

// MARK: - Claims

/// What a session token asserts: an account id, and nothing else.
struct SessionClaims: Codable, Sendable {
    let accountID: String
}

/// What a quote token asserts: a price this server named, for this rider, for
/// this journey.
///
/// The rider is in here so a quote cannot be passed between accounts, and the
/// journey is in here so a cheap quote for a short hop cannot be redeemed
/// against a long one.
struct QuoteClaims: Codable, Sendable {
    let accountID: String
    let fareCents: Int
    let vehicleClass: VehicleClass
    let riders: Int
    let metres: Double
    let seconds: Double
}

// MARK: - Middleware

/// Rejects a request that carries no valid session token, and hands the
/// account id to the routes behind it.
struct AuthMiddleware: AsyncMiddleware {
    let signer: Signer

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard let header = request.headers.bearerAuthorization?.token else {
            throw Abort(.unauthorized, reason: "missing bearer token")
        }
        let claims = try signer.verify(header, purpose: .session, as: SessionClaims.self)
        request.auth.login(AuthenticatedAccount(id: claims.accountID))
        return try await next.respond(to: request)
    }
}

/// The authenticated caller, as the routes see it.
struct AuthenticatedAccount: Authenticatable, Sendable {
    let id: String
}

extension Request {
    /// The account behind this request, or a 401.
    ///
    /// Routes call this instead of reading a header, so that there is exactly
    /// one place in the server where "who is this" is decided.
    func accountID() throws -> String {
        try auth.require(AuthenticatedAccount.self).id
    }
}
