import SwiftUI

/// First screen: the address of the PC and the CineVault user name and password.
struct AuthView: View {
    @EnvironmentObject var session: Session
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var fullName = ""
    @State private var phone = ""
    @State private var registering = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Text("CINEVAULT")
                        .font(.system(size: 34, weight: .heavy))
                        .foregroundColor(Theme.accent)
                        .padding(.top, 50)
                    Text("Your movies from your PC")
                        .font(.subheadline)
                        .foregroundColor(Theme.muted)
                        .padding(.bottom, 10)

                    Picker("", selection: $registering) {
                        Text("Sign in").tag(false)
                        Text("Create account").tag(true)
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("PC address").font(.caption).foregroundColor(Theme.muted)
                        TextField("192.168.1.20:8750", text: $address)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .padding(12)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("On the PC: open CineVault, press the iPhone button and type the address it shows.")
                            .font(.caption2)
                            .foregroundColor(Theme.muted)
                    }

                    if registering {
                        field("Your name", text: $fullName, secure: false)
                        field("Mobile Money number (optional)", text: $phone, secure: false)
                    }
                    field("User name", text: $username, secure: false)
                    field("Password", text: $password, secure: true)

                    if let m = message {
                        Text(m)
                            .font(.footnote)
                            .foregroundColor(Color(red: 1.0, green: 0.41, blue: 0.51))
                            .multilineTextAlignment(.center)
                    }

                    Button(action: submit) {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(registering ? "Create account" : "Sign in")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                    .padding(.top, 6)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
        }
        .onAppear {
            if address.isEmpty { address = session.baseURL }
            if username.isEmpty { username = session.username }
        }
    }

    private func field(_ title: String, text: Binding<String>, secure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundColor(Theme.muted)
            if secure {
                SecureField("", text: text)
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                TextField("", text: text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func submit() {
        message = nil
        busy = true
        let isNew = registering
        Task {
            do {
                if isNew {
                    try await session.register(address: address, name: fullName, username: username,
                                               password: password, phone: phone)
                } else {
                    try await session.login(address: address, username: username, password: password)
                }
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }
}
