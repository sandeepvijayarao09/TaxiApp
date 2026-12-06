//
//  HelpPage.swift
//  TaxiApp
//
//  Answers to things this app actually does.
//
//  No "contact support", no phone number, no chat bubble: there is nobody on
//  the other end, and a help screen whose only working feature is a dead
//  mailto link is worse than no help screen. Every answer below describes
//  behaviour that is in the code, and the fare answer is built from the same
//  constants the app charges with, so it cannot drift away from the truth.
//

import SwiftUI

struct HelpPage: View {
    /// The repository this app is built from. The most useful "support" a
    /// portfolio project can offer is the source.
    private let source = URL(string: "https://github.com/sandeepvijayarao09/TaxiApp")!

    var body: some View {
        List {
            Section("Fares") {
                answer("How is the fare worked out?", Self.fareExplanation)
                answer("Will I be charged?",
                       """
                       No. No payment is taken anywhere in this app and no card \
                       number is ever asked for. The payment method on the \
                       confirmation screen is a label.
                       """)
            }

            Section("Booking") {
                answer("What if no car is free?",
                       """
                       The booking is kept. The dispatcher looks again every \
                       second and assigns the first car that comes free, and \
                       the screen changes by itself when one does — there is \
                       nothing to tap, and tapping twice would book two rides.
                       """)
                answer("Can I book for later?",
                       """
                       Yes. Choose "Schedule later" before searching. Nothing \
                       is dispatched until the time you picked, so no car is \
                       held in the meantime. A time that has already passed \
                       counts as now.
                       """)
                answer("How do I cancel?",
                       """
                       Open the ride and tap Cancel, any time before the trip \
                       starts. Cancelled rides stay in Your rides rather than \
                       disappearing, so the list matches what happened.
                       """)
            }

            Section("Privacy") {
                answer("Why does it want my location?",
                       """
                       Only to fill in your pickup, and only while you are \
                       using the app. Nothing is sent anywhere until you book, \
                       and then only the pickup and drop-off you chose. \
                       Declining is fine: type the pickup instead.
                       """)
            }

            Section("This project") {
                answer("Where did my rides go?",
                       """
                       The server keeps everything in memory, so restarting it \
                       empties the list. That is a deliberate limitation of a \
                       demo, not a fault — a database is the one piece this \
                       project does not pretend to have.
                       """)
                Link(destination: source) {
                    Label("Source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
        }
        .navigationTitle("Help")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A question that opens onto its answer. Collapsed by default so the
    /// screen can be read as a list of questions, which is how anyone with a
    /// question actually uses one.
    private func answer(_ question: String, _ text: String) -> some View {
        DisclosureGroup(question) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 4)
        }
    }

    /// Built from ``Fare``'s own constants: change the price of a kilometre
    /// and this sentence changes with it.
    private static var fareExplanation: String {
        let money = { (amount: Double) in amount.formatted(.currency(code: "USD")) }
        return """
        \(money(Fare.base)) to start, then \(money(Fare.perKilometre)) a \
        kilometre and \(money(Fare.perMinute)) a minute, with a minimum of \
        \(money(Fare.minimum)). Share is cheaper and XL costs more. The server \
        works out the price and signs it, so the figure you are shown is the \
        figure you are charged — the app cannot change it on the way through.
        """
    }
}

#Preview {
    NavigationStack {
        HelpPage()
    }
}
