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

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    searchBar
                    scheduleToggle
                    CurrentLocationMap { name in
                        booking.start = name
                        path.append(.search)
                    }
                    recents
                    sponsored
                    NavigationLink("UIKit lifecycle demo", value: Route.lifecycle)
                        .font(.footnote)
                }
                .padding()
            }
            .navigationTitle("TaxiApp")
            .navigationDestination(for: Route.self) { route in
                destination(for: route)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // One button to one screen. What used to be a menu of
                    // three items is now a place that can hold more without
                    // becoming a list of unrelated verbs under a chevron.
                    Button {
                        path.append(.account)
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel("Account")
                }
            }
        }
        .environment(booking)
    }

    // MARK: Sections

    private var searchBar: some View {
        Button {
            path.append(.search)
        } label: {
            HStack {
                Image(systemName: "magnifyingglass")
                Text(booking.destination.isEmpty ? "Where to?" : booking.destination)
                Spacer()
            }
            .padding()
            .background(Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .foregroundStyle(.primary)
    }

    /// Bound to the shared booking, so the choice survives into the search screen.
    private var scheduleToggle: some View {
        Picker("When", selection: $booking.scheduleLater) {
            Text("Book now").tag(false)
            Text("Schedule later").tag(true)
        }
        .pickerStyle(.segmented)
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent").font(.headline)
            ForEach(recentSearches, id: \.self) { place in
                Button {
                    booking.destination = place
                    path.append(.search)
                } label: {
                    HStack {
                        Image(systemName: "clock")
                        Text(place)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .foregroundStyle(.primary)
            }
        }
    }

    private var sponsored: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Suggested for you").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(suggestions, id: \.self) { place in
                        Button {
                            booking.destination = place
                            path.append(.search)
                        } label: {
                            VStack(alignment: .leading) {
                                Image(systemName: "mappin.circle.fill").font(.title)
                                Text(place).font(.subheadline)
                                Text("Sponsored").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 140, height: 100)
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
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
        case .history:      HistoryPage()
        case .account:      AccountPage()
        case .profile:      ProfilePage()
        case .payment:      PaymentPage()
        case .help:         HelpPage()
        case .lifecycle:    LifecycleScreen()
        }
    }
}

#Preview {
    ContentView()
        .environment(Session(token: "preview-token"))
}
