//
//  RideState.swift
//  RideKit
//
//  The state machine. This is the heart of the server and the one file worth
//  reading twice.
//
//  Every change to a ride goes through `RideState.reduce`. Nothing anywhere else
//  is allowed to assign a state directly, which means an illegal transition —
//  completing a ride nobody ever started, cancelling one already finished — is
//  impossible rather than merely unlikely. The HTTP layer's whole job is to turn
//  a request into an event and hand it to this function.
//

import Foundation

/// Where a ride is in its life.
public enum RideState: String, Codable, Sendable, CaseIterable {
    /// Created, no driver yet. The rider sees "finding a driver".
    case requested
    /// A driver has accepted and is heading to the pickup.
    case matched
    /// The driver is at the pickup, waiting.
    case arrived
    /// The rider is in the car.
    case inProgress
    /// Dropped off. Terminal.
    case completed
    /// Called off by either side. Terminal.
    case cancelled

    /// No event can move the ride out of a terminal state.
    public var isTerminal: Bool {
        self == .completed || self == .cancelled
    }
}

/// Something that happened to a ride. Events are facts; states are conclusions.
public enum RideEvent: Sendable, Equatable {
    case matched(driverID: String)
    case arrived
    case started
    case completed
    case cancelled(reason: String)

    /// The wire name, so a client can post `{"event": "arrived"}`.
    public var name: String {
        switch self {
        case .matched:   "matched"
        case .arrived:   "arrived"
        case .started:   "started"
        case .completed: "completed"
        case .cancelled: "cancelled"
        }
    }
}

/// Why an event could not be applied.
public struct IllegalTransition: Error, Equatable, CustomStringConvertible {
    public let from: RideState
    public let event: String

    public var description: String {
        "a ride in state '\(from.rawValue)' cannot accept '\(event)'"
    }
}

extension RideState {

    /// The only way a ride changes state.
    ///
    /// - Returns: the new state.
    /// - Throws: ``IllegalTransition`` when the event makes no sense from here.
    ///   Throwing rather than ignoring is deliberate: a client that posts
    ///   `completed` to a ride nobody started has a bug, and silence would hide it.
    public func applying(_ event: RideEvent) throws -> RideState {
        switch (self, event) {
        case (.requested, .matched):    return .matched
        case (.matched,   .arrived):    return .arrived
        case (.arrived,   .started):    return .inProgress
        case (.inProgress, .completed): return .completed

        // Cancellable right up until the rider is in the car.
        case (.requested, .cancelled),
             (.matched,   .cancelled),
             (.arrived,   .cancelled):
            return .cancelled

        default:
            throw IllegalTransition(from: self, event: event.name)
        }
    }
}
