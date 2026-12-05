//
//  ContentView.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI

struct ContentView: View {
    @State private var recentSearches = ["Home", "Northeastern University", "SJC Airport"]
    @State private var suggestions = ["Santana Row", "Levi's Stadium", "Caltrain Station"]
    @State private var showSearch = false
    @State private var scheduleLater = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    // Search bar
                    Button {
                        showSearch = true
                    } label: {
                        HStack {
                            Image(systemName: "magnifyingglass")
                            Text("Where to?")
                            Spacer()
                        }
                        .padding()
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .foregroundStyle(.primary)
                    NavigationLink("UIKit lifecycle demo") { LifecycleScreen() }

                    // Book now / Schedule later
                    Picker("When", selection: $scheduleLater) {
                        Text("Book now").tag(false)
                        Text("Schedule later").tag(true)
                    }
                    .pickerStyle(.segmented)

                    // Recent searches
                    Text("Recent").font(.headline)
                    ForEach(recentSearches, id: \.self) { place in
                        HStack {
                            Image(systemName: "clock")
                            Text(place)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }

                    // Suggestions (ads)
                    Text("Suggested for you").font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(suggestions, id: \.self) { place in
                                VStack(alignment: .leading) {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.title)
                                    Text(place).font(.subheadline)
                                    Text("Sponsored")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(width: 140, height: 100)
                                .background(Color(.systemGray6))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("TaxiApp")
            .navigationDestination(isPresented: $showSearch) {
                Text("Search page coming next")
            }
        }
    }
}

#Preview {
    ContentView()
}
