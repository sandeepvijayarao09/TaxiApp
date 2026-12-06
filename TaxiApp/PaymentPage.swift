//
//  PaymentPage.swift
//  TaxiApp
//
//  Which payment method the rider prefers, and nothing else.
//
//  There is no "add a card" here, and there will not be one. Collecting a card
//  number means handling it, and handling it means PCI scope, a payment
//  processor and a server that is allowed to see the digits. The honest
//  version of this screen in a real app hands the whole job to Apple Pay or a
//  provider's SDK, which returns a token and never shows the app the card. So
//  this screen remembers a preference, and says so.
//

import SwiftUI

struct PaymentPage: View {
    @Environment(Booking.self) private var booking

    var body: some View {
        List {
            Section {
                ForEach(PaymentMethod.allCases) { method in
                    row(method)
                }
            } footer: {
                Text("Nothing is charged. No card number is asked for, stored or sent anywhere — this is the label that shows on the confirmation screen.")
            }
        }
        .navigationTitle("Payment")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ method: PaymentMethod) -> some View {
        Button {
            booking.payment = method
        } label: {
            HStack {
                Label(method.rawValue, systemImage: symbol(for: method))
                Spacer()
                if booking.payment == method {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(booking.payment == method ? [.isSelected] : [])
    }

    private func symbol(for method: PaymentMethod) -> String {
        switch method {
        case .card: "creditcard"
        case .applePay: "wallet.pass"
        }
    }
}

#Preview {
    NavigationStack {
        PaymentPage()
    }
    .environment(Booking())
}
