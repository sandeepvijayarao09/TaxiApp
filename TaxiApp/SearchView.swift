//
//  SearchView.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI

/// Collects the two place names and the rider count. It reads and writes the
/// shared ``Booking``, so the schedule choice made on the home screen is already
/// set when this screen opens.
struct SearchView: View {
    @Environment(Booking.self) private var booking
    @Binding var path: [Route]

    @State private var search = DestinationSearch()
    @State private var location = LocationProvider()
    @FocusState private var focused: Field?

    private enum Field { case start, destination }

    var body: some View {
        @Bindable var booking = booking

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button {
                    booking.scheduleLater.toggle()
                } label: {
                    Label(booking.scheduleLater ? "Later" : "Now", systemImage: "clock")
                }
                .buttonStyle(.bordered)

                Menu {
                    ForEach(1...4, id: \.self) { count in
                        Button("\(count) rider\(count > 1 ? "s" : "")") { booking.riders = count }
                    }
                } label: {
                    Label("\(booking.riders)", systemImage: "person.fill")
                }
                .buttonStyle(.bordered)
            }

            if booking.scheduleLater {
                DatePicker("Pickup time", selection: $booking.pickupTime, in: Date()...)
            }

            field("Start", text: $booking.start, field: .start)
            useMyLocation
            field("Where to?", text: $booking.destination, field: .destination)

            // Suggestions replace the spacer rather than pushing the button
            // off-screen, so the layout does not jump as the rider types.
            if focused == .destination && !search.suggestions.isEmpty {
                suggestionList
            } else {
                Spacer()
            }

            Button {
                search.clear()
                path.append(.results)
            } label: {
                Text("Find rides")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(booking.canSearch ? Color.black : Color.gray)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(!booking.canSearch)
        }
        .padding()
        .navigationTitle("Plan your ride")
        .onChange(of: booking.destination) { _, new in
            search.update(query: new)
        }
    }

    // MARK: Pickup

    private var useMyLocation: some View {
        HStack(spacing: 8) {
            Button {
                Task {
                    if let found = await location.current() {
                        booking.start = found.name
                    }
                }
            } label: {
                if location.status == .locating {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Use my location", systemImage: "location.fill")
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .disabled(location.status == .locating)

            Spacer()
        }
        .overlay(alignment: .bottomLeading) {
            if case .failed(let why) = location.status {
                Text(why)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .offset(y: 16)
            }
        }
    }

    // MARK: Destination

    private var suggestionList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(search.suggestions) { suggestion in
                    Button {
                        booking.destination = suggestion.searchText
                        search.clear()
                        focused = nil
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.title)
                                    .foregroundStyle(.primary)
                                if !suggestion.subtitle.isEmpty {
                                    Text(suggestion.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    Divider()
                }
            }
        }
        .frame(maxHeight: 260)
    }

    private func field(_ placeholder: String, text: Binding<String>, field: Field) -> some View {
        HStack {
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused, equals: field)

            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                    if field == .destination { search.clear() }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    @Previewable @State var path: [Route] = []
    return NavigationStack { SearchView(path: $path) }
        .environment(Booking())
}
