//
//  LocationProvider.swift
//  TaxiApp
//
//  "Where am I", for the pickup field.
//
//  `CLLocationUpdate.liveUpdates()` rather than `CLLocationManagerDelegate`:
//  the async sequence prompts for permission on its own and reports refusal as
//  a value on the update, so the whole thing is a function with a return value
//  instead of an object with a callback and three possible orders of events.
//

import Foundation
import CoreLocation
import MapKit

@MainActor
@Observable
final class LocationProvider {

    enum Status: Equatable {
        case idle
        case locating
        case failed(String)
    }

    private(set) var status: Status = .idle

    /// Whether a fix can be taken without putting a permission alert on
    /// screen. Reading the status does not prompt; starting the updates does,
    /// which is the whole distinction a screen needs to decide whether it may
    /// help itself or has to ask.
    var isAuthorized: Bool {
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: true
        default: false
        }
    }

    /// The rider's position, and the best name we can put on it.
    ///
    /// Returns nil rather than throwing on refusal: being asked for your
    /// location and saying no is an ordinary thing a person does, not an error
    /// the app should report back to them in red.
    func current() async -> (coordinate: CLLocationCoordinate2D, name: String)? {
        status = .locating
        do {
            for try await update in CLLocationUpdate.liveUpdates(.default) {
                if update.authorizationDenied || update.authorizationRestricted {
                    status = .failed("Location is off for TaxiApp. Settings › Privacy › Location.")
                    return nil
                }
                guard let location = update.location else { continue }

                let name = await Self.name(for: location) ?? "Current location"
                status = .idle
                return (location.coordinate, name)
            }
            // The sequence ended without ever producing a fix.
            status = .failed("Couldn't get a location fix.")
            return nil
        } catch {
            status = .failed(error.localizedDescription)
            return nil
        }
    }

    /// Turns a fix into something worth showing in a text field.
    ///
    /// A street address, not "37.3297, -121.9024". The planner geocodes the
    /// pickup by name later, so this has to be a name a search can find again.
    /// `MKReverseGeocodingRequest`, not `CLGeocoder`: the latter is deprecated
    /// in iOS 26 and this project does not ship warnings.
    private static func name(for location: CLLocation) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first
        else { return nil }

        // The name is usually a building or a landmark; the short address is
        // the fallback that still reads like somewhere a car can stop.
        if let spot = item.name, !spot.isEmpty { return spot }
        return item.address?.shortAddress
    }
}
