//
//  CurrentLocationMap.swift
//  TaxiApp
//
//  The home screen's map: where you are, with a pin on it.
//
//  It does not ask for permission on sight. A location prompt that appears the
//  moment an app opens, before the person has asked for anything, is the one
//  every rider has learned to refuse — and a refusal is sticky, so the cost of
//  asking too early is paid for the lifetime of the install. If permission is
//  already granted the map fills itself in; if it is not, the card says what it
//  would show and waits to be asked.
//

import SwiftUI
import MapKit
import CoreLocation

struct CurrentLocationMap: View {
    /// Called with the place name when the rider taps the map, so the home
    /// screen can open the planner with the pickup already filled in. A map
    /// that cannot be acted on is decoration.
    var onTap: (String) -> Void

    @State private var location = LocationProvider()
    @State private var here: Place?
    @State private var camera: MapCameraPosition = .automatic

    private struct Place {
        let coordinate: CLLocationCoordinate2D
        let name: String
    }

    var body: some View {
        Group {
            if let here {
                map(here)
            } else {
                placeholder
            }
        }
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task {
            // Only without a prompt. The rider asks for the rest.
            if location.isAuthorized { await locate() }
        }
    }

    // MARK: Found

    private func map(_ place: Place) -> some View {
        Map(position: $camera, interactionModes: []) {
            // The same annotation shape as the car on the ride screen: one
            // visual language for "a thing at a point", so the two screens
            // look like one app.
            Annotation(place.name, coordinate: place.coordinate) {
                Image(systemName: "mappin")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(7)
                    .background(Circle().fill(.black))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            }
            // Title hidden, not omitted: the nameplate already says where
            // this is, and VoiceOver still has something to read.
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        // Top, not bottom: Apple's Maps attribution sits in the bottom-left
        // corner and may not be covered.
        .overlay(alignment: .topLeading) { nameplate(place.name) }
        .contentShape(.rect)
        .onTapGesture { onTap(place.name) }
    }

    private func nameplate(_ name: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "location.fill")
                .font(.caption2)
            Text(name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .padding(12)
    }

    // MARK: Not found yet

    @ViewBuilder
    private var placeholder: some View {
        ZStack {
            Color(.systemGray6)

            switch location.status {
            case .locating:
                ProgressView()
            case .failed(let why):
                VStack(spacing: 8) {
                    Text(why)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Try again") { Task { await locate() } }
                        .font(.subheadline)
                }
                .padding(.horizontal, 24)
            case .idle:
                Button {
                    Task { await locate() }
                } label: {
                    Label("Show my location", systemImage: "location")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: Work

    private func locate() async {
        guard let found = await location.current() else { return }
        here = Place(coordinate: found.coordinate, name: found.name)
        camera = .region(MKCoordinateRegion(
            center: found.coordinate,
            latitudinalMeters: 700,
            longitudinalMeters: 700
        ))
    }
}

#Preview {
    CurrentLocationMap { _ in }
        .padding()
}
