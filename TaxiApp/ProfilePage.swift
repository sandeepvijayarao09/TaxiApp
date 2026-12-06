//
//  ProfilePage.swift
//  TaxiApp
//
//  Setting a photo and a name.
//
//  The two halves behave differently on purpose, and the screen admits it.
//  The name is sent to the server and comes back on every sign-in, on this
//  phone or any other. The photo is written to this device and goes no
//  further — see ``ProfilePicture`` for why. Pretending both were the same
//  would mean a rider who changed phones wondering where their face went.
//

import SwiftUI
import PhotosUI

struct ProfilePage: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    /// Swapped for ``StubAuthService`` in previews and tests.
    var service: any AuthService = HTTPAuthService()

    @State private var name = ""
    @State private var picked: PhotosPickerItem?
    @State private var saving = false
    @State private var problem: String?

    private var picture = ProfilePicture.shared

    var body: some View {
        Form {
            Section {
                portrait
            }

            Section {
                TextField("Your name", text: $name)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
            } header: {
                Text("Name")
            } footer: {
                Text(nameFooter)
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .disabled(!canSave)
                }
            }
        }
        .task { name = session.displayName ?? "" }
        .onChange(of: picked) { _, item in
            Task { await adopt(item) }
        }
        .alert("Couldn't save", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    // MARK: The photo

    private var portrait: some View {
        VStack(spacing: 12) {
            Avatar(image: picture.image, initial: initial, side: 96)

            PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) {
                Text(picture.image == nil ? "Choose a photo" : "Change photo")
            }

            if picture.image != nil {
                Button("Remove photo", role: .destructive) { picture.clear() }
                    .font(.subheadline)
            }

            Text("Kept on this iPhone. It isn't uploaded, so it won't follow you to another device.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowBackground(Color.clear)
    }

    private var initial: String {
        Self.initial(name: name.isEmpty ? session.displayName : name,
                     email: session.email)
    }

    /// The letter to show when there is no photo: the name's if there is one,
    /// otherwise the email's. Internal so a test can pin it.
    static func initial(name: String?, email: String?) -> String {
        let source = [name, email]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return source?.first.map { String($0).uppercased() } ?? "?"
    }

    // MARK: The name

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        trimmed.count <= 60 && trimmed != (session.displayName ?? "")
    }

    /// Quiet until the name is nearly too long, then exact. A character count
    /// shown from the first keystroke is a limit announced as a target.
    private var nameFooter: String {
        if trimmed.count > 60 {
            "\(trimmed.count - 60) characters too long."
        } else if trimmed.count > 50 {
            "\(60 - trimmed.count) characters left."
        } else {
            "Shown instead of your email. Leave it blank to go back to the address you signed up with."
        }
    }

    // MARK: Work

    private func adopt(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                problem = "That photo couldn't be read."
                return
            }
            try picture.save(data)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func save() async {
        guard canSave, let token = session.token else { return }
        saving = true
        defer { saving = false }
        do {
            session.adopt(try await service.rename(to: trimmed, token: token))
            dismiss()
        } catch let error as RideServiceError where error.isUnauthorized {
            session.signOut()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A round portrait, or the one letter we have instead. Shared by the account
/// screen and the editor so the two can never drift into looking different.
struct Avatar: View {
    let image: UIImage?
    let initial: String
    var side: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initial)
                    .font(.system(size: side * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: side, height: side)
                    .background(.tint)
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack {
        ProfilePage(service: StubAuthService())
    }
    .environment(Session(token: "preview-token",
                         email: "rider@example.com",
                         displayName: "Sandeep",
                         memberSince: Date(timeIntervalSince1970: 1_780_000_000)))
}
