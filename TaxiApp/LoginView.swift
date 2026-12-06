//
//  LoginView.swift
//  TaxiApp
//
//  Sign in, or make an account. One screen for both, because they ask for the
//  same two things and a separate screen for each is a navigation decision the
//  rider has to make before they understand it.
//

import SwiftUI

struct LoginView: View {
    @Environment(Session.self) private var session

    var service: AuthService = HTTPAuthService()

    private enum Mode { case signIn, register }

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?

    @FocusState private var focus: Field?
    private enum Field { case email, password }

    /// The server's floor. Checked here too so the rider finds out while they
    /// are typing rather than after a round trip — but the server still
    /// enforces it, because a client-side rule is a courtesy, not a control.
    private var passwordIsLongEnough: Bool { password.count >= 10 }

    private var canSubmit: Bool {
        !busy && email.contains("@") &&
            (mode == .signIn ? !password.isEmpty : passwordIsLongEnough)
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 8) {
                Image(systemName: "car.fill")
                    .font(.system(size: 44))
                Text("TaxiApp")
                    .font(.largeTitle.bold())
                Text(mode == .signIn ? "Sign in to book a ride" : "Create an account")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }

                // `.newPassword` on the register path asks the system to offer
                // a strong generated password and save it; `.password` on the
                // sign-in path asks it to fill an existing one. Using the
                // wrong one is why some apps never offer to autofill.
                SecureField("Password", text: $password)
                    .textContentType(mode == .signIn ? .password : .newPassword)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { if canSubmit { Task { await submit() } } }

                if mode == .register && !password.isEmpty && !passwordIsLongEnough {
                    Text("At least 10 characters.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .textFieldStyle(.roundedBorder)

            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Button {
                Task { await submit() }
            } label: {
                Group {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Text(mode == .signIn ? "Sign in" : "Create account")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(canSubmit ? Color.black : Color(.systemGray4))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(!canSubmit)

            Button(mode == .signIn ? "Create an account" : "I already have an account") {
                withAnimation {
                    mode = mode == .signIn ? .register : .signIn
                    problem = nil
                }
            }
            .font(.subheadline)

            Spacer()
            Spacer()
        }
        .padding(24)
        .onAppear { focus = .email }
    }

    private func submit() async {
        busy = true
        problem = nil
        do {
            let response = mode == .signIn
                ? try await service.login(email: email, password: password)
                : try await service.register(email: email, password: password)
            // Clear it the moment it has been spent. It is not needed again,
            // and a password sitting in view state is a password in a memory
            // dump and in every SwiftUI diff until the view goes away.
            password = ""
            busy = false
            session.begin(response)
        } catch {
            busy = false
            problem = error.localizedDescription
        }
    }
}

#Preview("Sign in") {
    LoginView(service: StubAuthService())
        .environment(Session(token: nil))
}

#Preview("Rejected") {
    LoginView(service: StubAuthService(
        failure: .rejected(status: 401, reason: "email or password is wrong")))
        .environment(Session(token: nil))
}
