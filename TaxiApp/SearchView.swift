//
//  SearchView.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI

struct SearchView: View {
    @State private var start = "Current location"
    @State private var destination = ""
    @State private var riders = 1
    @State private var scheduleLater = false
    @State private var rideTime = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Mini buttons
            HStack {
                Button {
                    scheduleLater.toggle()
                } label: {
                    Label(scheduleLater ? "Later" : "Now", systemImage: "clock")
                }
                .buttonStyle(.bordered)

                Menu {
                    ForEach(1...4, id: \.self) { n in
                        Button("\(n) rider\(n > 1 ? "s" : "")") { riders = n }
                    }
                } label: {
                    Label("\(riders)", systemImage: "person.fill")
                }
                .buttonStyle(.bordered)
            }

            if scheduleLater {
                DatePicker("Pickup time", selection: $rideTime, in: Date()...)
            }

            // Start and destination
            TextField("Start", text: $start)
                .padding()
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))

            TextField("Where to?", text: $destination)
                .padding()
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))

            Spacer()

            Button("Find rides") { }
                .frame(maxWidth: .infinity)
                .padding()
                .background(destination.isEmpty ? Color.gray : Color.black)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .disabled(destination.isEmpty)
        }
        .padding()
        .navigationTitle("Plan your ride")
    }
}

#Preview {
    NavigationStack { SearchView() }
}
