//
//  AccountPage.swift
//  TaxiApp
//
//  The rider's own corner of the app: who they are signed in as, the rides
//  they have booked, how they mean to pay, and the way out.
//
//  This replaces a toolbar menu that held three items and had nowhere to grow.
//  A menu is a fine home for two actions and a poor one for a section: it
//  cannot show the account it belongs to, every item has to be one tap deep,
//  and nothing in it can be read without opening it first.
//

import SwiftUI

struct AccountPage: View {
    @Environment(Session.self) private var session
    @Environment(Booking.self) private var booking

    @State private var confirmingSignOut = false

    private var picture = ProfilePicture.shared

    var body: some View {
        List {
            Section {
                // The header is the way in to editing it. A separate "Edit
                // profile" row below the thing it edits is a row that exists
                // because the header was not tappable.
                NavigationLink(value: Route.profile) { identity }
            }

            Section("Rides") {
                link("Your rides", "clock.arrow.circlepath", to: .history)
            }

            Section("Preferences") {
                link("Payment", "creditcard", to: .payment,
                     detail: booking.payment.rawValue)
            }

            Section("Support") {
                link("Help", "questionmark.circle", to: .help)
            }

            Section {
                Button("Sign out", role: .destructive) { confirmingSignOut = true }
            } footer: {
                about
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        // An alert rather than a confirmation dialog, which SwiftUI puts on
        // screen here as a popover anchored to the row — and a popover shows
        // no Cancel, whether or not you write one, because tapping outside is
        // meant to be the way out. For a destructive action that is too
        // quiet: the way back should be a button you can see.
        .alert("Sign out?", isPresented: $confirmingSignOut) {
            Button("Sign out", role: .destructive) { session.signOut() }
            Button("Cancel", role: .cancel) { }
        } message: {
            // Worth saying: there is no "remember me" to fall back on, and the
            // rider has no way to know that from the button alone.
            Text("You'll need your email and password to sign back in.")
        }
    }

    // MARK: Who

    private var identity: some View {
        HStack(spacing: 14) {
            Avatar(image: picture.image,
                   initial: ProfilePage.initial(name: session.displayName,
                                                email: session.email),
                   side: 52)

            VStack(alignment: .leading, spacing: 2) {
                // The name when there is one, the address when there is not:
                // an account with no name should look like an account, not
                // like a line of missing text above an email.
                Text(session.displayName ?? session.email ?? "Signed in")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if session.displayName != nil, let email = session.email {
                    Text(email)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if let since = session.memberSince {
                    Text("Member since \(since.formatted(.dateTime.month(.wide).year()))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    // MARK: Rows

    private func link(_ title: String,
                      _ symbol: String,
                      to route: Route,
                      detail: String? = nil) -> some View {
        NavigationLink(value: route) {
            HStack {
                Label(title, systemImage: symbol)
                if let detail {
                    Spacer()
                    Text(detail).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Footer

    private var about: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TaxiApp \(Self.version)")
            Text("A portfolio project. No real cars, and no money changes hands.")
        }
        .padding(.top, 8)
    }

    /// Read from the bundle rather than written here, so it cannot disagree
    /// with the build the rider is actually holding.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }
}

#Preview {
    NavigationStack {
        AccountPage()
    }
    .environment(Session(token: "preview-token",
                         email: "rider@example.com",
                         displayName: "Sandeep",
                         memberSince: Date(timeIntervalSince1970: 1_780_000_000)))
    .environment(Booking())
}
