//
//  ContentView.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI

/// The home screen, and the owner of the navigation stack for the whole booking
/// flow. Every other screen pushes onto `path` rather than managing its own
/// `isPresented` flag, so "start over" is one line: `path = []`.
struct ContentView: View {
    @State private var booking = Booking()
    @State private var path: [Route] = []

    private let recentSearches = ["Santa Clara University", "Northeastern University Oakland", "SJC Airport"]
    private let suggestions = ["Santana Row", "Levi's Stadium", "Caltrain Station"]

    /// Saved places. The icon and colour travel with the place so the same
    /// destination looks the same wherever it is shown.
    private let shortcuts: [(name: String, place: String, icon: String, tint: Color)] = [
        ("Home", "Santa Clara University", "house.fill", Brand.primary),
        ("Work", "Santana Row", "briefcase.fill", Brand.info),
        ("Airport", "SJC Airport", "airplane", Brand.accent),
    ]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    hero
                    shortcutRow
                    whenToGo
                    recents
                    sponsored
                    lifecycleLink
                }
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.xxl)
            }
            .background(Brand.canvas)
            .navigationTitle("TaxiApp")
            .navigationDestination(for: Route.self) { route in
                destination(for: route)
            }
        }
        .tint(Brand.primary)
        .environment(booking)
    }

    // MARK: Hero

    /// The one coloured block on the screen, and the screen's single focal
    /// point: everything else is neutral so this is unambiguously where the eye
    /// lands first.
    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.s) {
                Image(systemName: "car.side.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(Brand.accent)
                Text("RIDE ANYWHERE")
                    .font(.caption.weight(.bold))
                    // Small all-caps labels need positive tracking or they read
                    // as a jammed-together word.
                    .tracking(1.4)
                    .foregroundStyle(Brand.onPrimary.opacity(0.85))
            }

            Text("Where to?")
                // Large display type wants tight leading and slightly negative
                // tracking; at default settings it floats.
                .font(.system(size: 34, weight: .bold))
                .tracking(-0.5)
                .foregroundStyle(Brand.onPrimary)

            Button {
                path.append(.search)
            } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: "magnifyingglass")
                        .font(.headline)
                        .foregroundStyle(Brand.primary)
                    Text(booking.destination.isEmpty ? "Search a destination" : booking.destination)
                        .font(.body.weight(.medium))
                        .foregroundStyle(booking.destination.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Brand.primary)
                }
                .padding(Space.l)
                .background {
                    RoundedRectangle(cornerRadius: Radius.control)
                        .fill(Brand.canvas)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.card + 6)
                .fill(Brand.primaryGradient)
        }
        .shadow(color: .black.opacity(0.18), radius: 18, y: 10)
        .padding(.top, Space.s)
    }

    // MARK: Saved places

    private var shortcutRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.m) {
                ForEach(shortcuts, id: \.name) { shortcut in
                    Button {
                        booking.destination = shortcut.place
                        path.append(.search)
                    } label: {
                        Label(shortcut.name, systemImage: shortcut.icon)
                    }
                    .buttonStyle(ChipButton(tint: shortcut.tint))
                }

                Button {
                    path.append(.search)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .buttonStyle(ChipButton(tint: Color(.systemGray)))
            }
            // The row scrolls edge to edge, but the chips still start on the
            // same left margin as everything else.
            .padding(.horizontal, Space.l)
        }
        .padding(.horizontal, -Space.l)
    }

    // MARK: When

    /// Two chips rather than a segmented control: the choice is worth seeing
    /// from across the room, and the selected state carries the brand colour.
    private var whenToGo: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("When")
            HStack(spacing: Space.m) {
                Button {
                    booking.scheduleLater = false
                } label: {
                    Label("Book now", systemImage: "bolt.fill")
                }
                .buttonStyle(ChipButton(tint: Brand.success, filled: !booking.scheduleLater))

                Button {
                    booking.scheduleLater = true
                } label: {
                    Label("Schedule", systemImage: "calendar")
                }
                .buttonStyle(ChipButton(tint: Brand.primary, filled: booking.scheduleLater))

                Spacer()
            }
        }
    }

    // MARK: Recents

    private var recents: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Recent")

            VStack(spacing: 0) {
                ForEach(Array(recentSearches.enumerated()), id: \.element) { index, place in
                    Button {
                        booking.destination = place
                        path.append(.search)
                    } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: "clock.arrow.circlepath")
                                .iconBadge(Brand.info, size: 36)
                            Text(place)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, Space.m)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    // Dividers between rows but not after the last one, and
                    // inset past the icon so the text column reads as a column.
                    if index < recentSearches.count - 1 {
                        Divider().padding(.leading, 36 + Space.m)
                    }
                }
            }
            .card(padding: Space.l)
        }
    }

    // MARK: Sponsored

    private var sponsored: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Suggested for you")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.m) {
                    ForEach(Array(suggestions.enumerated()), id: \.element) { index, place in
                        let tint = [Brand.primary, Brand.success, Brand.accent][index % 3]

                        Button {
                            booking.destination = place
                            path.append(.search)
                        } label: {
                            VStack(alignment: .leading, spacing: Space.s) {
                                Image(systemName: "mappin.and.ellipse")
                                    .iconBadge(tint, size: 38)
                                Spacer(minLength: Space.s)
                                Text(place)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                Text("Sponsored")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(tint)
                            }
                            .frame(width: 150, height: 140, alignment: .leading)
                            .padding(Space.l)
                            .background {
                                RoundedRectangle(cornerRadius: Radius.card)
                                    .fill(tint.opacity(0.10))
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: Radius.card)
                                    .strokeBorder(tint.opacity(0.22), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Space.l)
            }
            .padding(.horizontal, -Space.l)
        }
    }

    // MARK: Bits

    private var lifecycleLink: some View {
        NavigationLink(value: Route.lifecycle) {
            HStack(spacing: Space.s) {
                Image(systemName: "arrow.triangle.2.circlepath")
                Text("UIKit lifecycle demo")
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(Space.m)
            .background {
                RoundedRectangle(cornerRadius: Radius.control)
                    .fill(Brand.surface)
            }
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(.primary)
    }

    // MARK: Routing

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .search:       SearchView(path: $path)
        case .results:      ResultsPage(path: $path)
        case .confirmation: ConfirmationPage(path: $path)
        case .driverSearch: DriverSearchPage(path: $path)
        case .driverComing: DriverComingPage(path: $path)
        case .ride:         RidePage(path: $path)
        case .lifecycle:    LifecycleScreen()
        }
    }
}

#Preview {
    ContentView()
}
