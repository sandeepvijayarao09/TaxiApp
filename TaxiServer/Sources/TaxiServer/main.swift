//
//  main.swift
//  TaxiServer
//
//  Start with:  swift run TaxiServer
//  Then:        curl localhost:8099/health
//

import Foundation
import Vapor
import RideKit

var environment = try Environment.detect()
try LoggingSystem.bootstrap(from: &environment)

let app = try await Application.make(environment)

do {
    // Dates as ISO-8601 both ways, so the iOS client can use
    // `JSONDecoder.DateDecodingStrategy.iso8601` and nothing else.
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    ContentConfiguration.global.use(encoder: encoder, for: .json)

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    ContentConfiguration.global.use(decoder: decoder, for: .json)

    // The simulator reaches the host as localhost, so no extra setup is needed
    // to call this from the app running on a simulator.
    //
    // Port 8099, not 8080: something else on this machine already listens on
    // 8080. Override with PORT=9000 swift run TaxiServer.
    app.http.server.configuration.hostname = "127.0.0.1"
    app.http.server.configuration.port = Environment.get("PORT").flatMap(Int.init) ?? 8099

    let store = Store()
    let accounts = Accounts()
    let signer = Signer.fromEnvironment(logger: app.logger)
    try routes(app, store: store, accounts: accounts, signer: signer)

    // The dispatcher loop. One second is far more often than a real fleet
    // needs re-matching, and exactly often enough that a car visibly moves on
    // the rider's map.
    //
    // A loop rather than a cron or a queue because the whole server is one
    // process holding its state in memory; the moment that stops being true
    // this becomes a job that several instances must not run at once.
    let tickInterval = 1.0
    let ticker = Task {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(tickInterval))
            if Task.isCancelled { return }
            let matched = await store.tick(elapsed: tickInterval)
            if matched > 0 {
                app.logger.info("dispatcher matched \(matched) waiting ride(s)")
            }
        }
    }
    defer { ticker.cancel() }

    try await app.execute()
} catch {
    app.logger.report(error: error)
    try? await app.asyncShutdown()
    throw error
}

try await app.asyncShutdown()
