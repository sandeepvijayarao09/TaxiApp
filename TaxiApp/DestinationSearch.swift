//
//  DestinationSearch.swift
//  TaxiApp
//
//  As-you-type destination suggestions.
//
//  `MKLocalSearchCompleter` rather than running `MKLocalSearch` on every
//  keystroke: the completer is built for partial input, debounces for us, and
//  returns a title and subtitle pair meant for exactly this list. Searching on
//  each keystroke would be slower, noisier and rate limited.
//

import Foundation
import MapKit
import Observation

@MainActor
@Observable
final class DestinationSearch: NSObject, MKLocalSearchCompleterDelegate {

    /// One suggestion. `MKLocalSearchCompletion` is not `Identifiable` and is
    /// a class, so it is wrapped rather than used directly in a `ForEach`.
    struct Suggestion: Identifiable, Hashable {
        let id = UUID()
        let title: String
        let subtitle: String

        /// What goes in the field when this row is tapped. The subtitle is
        /// usually the city, and including it is the difference between
        /// geocoding "Santana Row" and geocoding the right Santana Row.
        var searchText: String {
            subtitle.isEmpty ? title : "\(title), \(subtitle)"
        }
    }

    private(set) var suggestions: [Suggestion] = []

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        // Addresses and places, not "query" results like "coffee near me":
        // the field is asking where the rider wants to be dropped.
        completer.resultTypes = [.address, .pointOfInterest]
        // Biased to San Jose, because a completer with no region returns
        // Springfields from six countries.
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 37.3382, longitude: -121.8863),
            latitudinalMeters: 60_000,
            longitudinalMeters: 60_000
        )
    }

    func update(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            // One character matches most of the map. Clearing rather than
            // searching also stops the list flickering as the field empties.
            suggestions = []
            completer.queryFragment = ""
            return
        }
        completer.queryFragment = trimmed
    }

    func clear() {
        suggestions = []
        completer.queryFragment = ""
    }

    // MARK: MKLocalSearchCompleterDelegate

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let found = completer.results.prefix(6).map {
            Suggestion(title: $0.title, subtitle: $0.subtitle)
        }
        Task { @MainActor in self.suggestions = Array(found) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        // A failed completion is not worth a message. The rider can still type
        // the whole name and press Find rides, which geocodes independently.
        Task { @MainActor in self.suggestions = [] }
    }
}
