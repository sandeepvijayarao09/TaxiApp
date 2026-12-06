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

            field("Start", text: $booking.start)
            field("Where to?", text: $booking.destination)

            Spacer()

            Button {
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
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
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
