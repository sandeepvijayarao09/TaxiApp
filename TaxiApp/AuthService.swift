//
//  AuthService.swift
//  TaxiApp
//
//  Signing in, and the one place the app keeps who it is.
//
//  The password is handled exactly once, in `register` or `login`, and is
//  never stored, never logged, and never put in a model object. What survives
//  the call is the token, and the token goes to the Keychain.
//

import Foundation
import Observation

/// What the server returns from register, login and `/v1/me`.
struct SessionResponse: Decodable {
    let token: String
    let expiresInSeconds: Int
    let accountID: String
    let email: String
    /// What the rider is called, when they have said so. Absent rather than
    /// empty when they have not, because "" is a name somebody chose.
    let displayName: String?
    /// When this account was opened, for the account screen to show.
    ///
    /// Optional because the app and the server ship separately: a build of the
    /// app that insisted on this field could not sign in at all against a
    /// server deployed before the field existed, which is a steep price for one
    /// line of grey text.
    let memberSince: Date?
}

protocol AuthService: Sendable {
    func register(email: String, password: String) async throws -> SessionResponse
    func login(email: String, password: String) async throws -> SessionResponse
    /// Confirms a stored token is still good, and says who it belongs to.
    func me(token: String) async throws -> SessionResponse
    /// Sets what the rider would like to be called; nil or blank clears it.
    func rename(to name: String?, token: String) async throws -> SessionResponse
}

/// Talks to TaxiServer's `/v1/auth` endpoints.
struct HTTPAuthService: AuthService {
    var baseURL = URL(string: "http://localhost:8099")!

    private struct Credentials: Encodable {
        let email: String
        let password: String
    }

    func register(email: String, password: String) async throws -> SessionResponse {
        try await post("v1/auth/register", Credentials(email: email, password: password))
    }

    func login(email: String, password: String) async throws -> SessionResponse {
        try await post("v1/auth/login", Credentials(email: email, password: password))
    }

    func me(token: String) async throws -> SessionResponse {
        var request = URLRequest(url: baseURL.appending(path: "v1/me"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await perform(request)
    }

    func rename(to name: String?, token: String) async throws -> SessionResponse {
        struct Update: Encodable { let displayName: String }
        // Always a string, never an absent key: on the server a missing field
        // means "leave it alone", and clearing a name has to be something the
        // app can actually say.
        var request = URLRequest(url: baseURL.appending(path: "v1/me"))
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Update(displayName: name ?? ""))
        return try await perform(request)
    }

    private func post<Body: Encodable>(_ path: String, _ body: Body) async throws -> SessionResponse {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> SessionResponse {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw RideServiceError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Body: Decodable { let reason: String }
            let reason = (try? JSONDecoder().decode(Body.self, from: data))?.reason
                ?? "The ride service returned \(status)."
            throw RideServiceError.rejected(status: status, reason: reason)
        }
        return try Wire.decoder.decode(SessionResponse.self, from: data)
    }
}

/// Answers from memory, for previews and tests. Accepts any password of a
/// plausible length so previews do not need a server.
struct StubAuthService: AuthService {
    var failure: RideServiceError?

    func register(email: String, password: String) async throws -> SessionResponse {
        try reply(email)
    }

    func login(email: String, password: String) async throws -> SessionResponse {
        try reply(email)
    }

    func me(token: String) async throws -> SessionResponse {
        try reply("rider@example.com")
    }

    func rename(to name: String?, token: String) async throws -> SessionResponse {
        try reply("rider@example.com", named: name)
    }

    private func reply(_ email: String, named name: String? = nil) throws -> SessionResponse {
        if let failure { throw failure }
        return SessionResponse(token: "stub-token", expiresInSeconds: 86_400,
                               accountID: "acct_stub", email: email,
                               displayName: name,
                               memberSince: Date(timeIntervalSince1970: 1_780_000_000))
    }
}

// MARK: - Session

/// Who the app is signed in as.
///
/// The token is read from the Keychain at launch, so a rider who signed in
/// yesterday is still signed in today without typing anything. It is only
/// believed after `confirm()` has asked the server, because a token can expire
/// or be signed by a key the server no longer has.
@Observable
final class Session {
    private(set) var token: String?
    private(set) var email: String?
    private(set) var displayName: String?
    private(set) var memberSince: Date?
    /// True once the stored token has been checked against the server, or once
    /// we know there isn't one. Until then the app shows a splash rather than
    /// flashing the login screen at someone who is already signed in.
    private(set) var isResolved = false

    var isSignedIn: Bool { token != nil }

    init(token: String? = nil,
         email: String? = nil,
         displayName: String? = nil,
         memberSince: Date? = nil) {
        self.token = token ?? KeychainItem.sessionToken.read()
        self.email = email
        self.displayName = displayName
        self.memberSince = memberSince
        self.isResolved = (token != nil)
    }

    /// Stores a token that the server has just issued.
    func begin(_ response: SessionResponse) {
        try? KeychainItem.sessionToken.save(response.token)
        token = response.token
        email = response.email
        displayName = response.displayName
        memberSince = response.memberSince
        isResolved = true
    }

    /// Forgets the token, locally.
    ///
    /// Only locally: this server cannot revoke a token before it expires, so
    /// signing out here does not invalidate a copy taken from the device. That
    /// is the honest limitation of signing tokens with no denylist behind them.
    /// Takes the server's word for who this account is, after a call that
    /// returns the account rather than a new token.
    func adopt(_ response: SessionResponse) {
        email = response.email
        displayName = response.displayName
        memberSince = response.memberSince
    }

    func signOut() {
        KeychainItem.sessionToken.delete()
        token = nil
        email = nil
        displayName = nil
        memberSince = nil
        isResolved = true
    }

    /// Asks the server whether the stored token is still worth anything.
    ///
    /// A token rejected by the server is discarded rather than kept and
    /// retried: every later call would fail the same way, and the rider would
    /// see a string of errors instead of a login screen. A network failure is
    /// treated differently — the token might be perfectly good and the server
    /// merely unreachable, so it is kept.
    func confirm(using service: any AuthService) async {
        guard let token else {
            isResolved = true
            return
        }
        do {
            let response = try await service.me(token: token)
            adopt(response)
        } catch RideServiceError.rejected {
            signOut()
        } catch {
            // Offline. Keep the token and let the first real call decide.
        }
        isResolved = true
    }
}
