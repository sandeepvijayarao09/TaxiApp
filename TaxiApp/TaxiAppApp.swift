//
//  TaxiAppApp.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import SwiftUI

@main
struct TaxiAppApp: App {
    @State private var session = Session()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
        }
    }
}

/// Decides whether the rider sees the app or the login screen.
///
/// The third state matters as much as the other two. A token read from the
/// Keychain is not yet known to be good, so the app waits rather than showing
/// the login screen to someone who is already signed in and snatching it away
/// a moment later.
struct RootView: View {
    @Environment(Session.self) private var session

    var auth: AuthService = HTTPAuthService()

    var body: some View {
        Group {
            if !session.isResolved {
                ProgressView()
            } else if session.isSignedIn {
                ContentView()
            } else {
                LoginView()
            }
        }
        .task { await session.confirm(using: auth) }
    }
}
