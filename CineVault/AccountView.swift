import SwiftUI

struct AccountView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var library: Library
    @EnvironmentObject var offline: Offline
    @State private var showPass = false
    @State private var confirmDelete = false

    private var passText: String {
        let a = library.access
        if !a.needsPass { return "Free (no pass needed)" }
        if a.active { return a.ends.isEmpty ? "Active" : "Active until " + prettyDate(a.ends) }
        return "No active pass"
    }

    private var playable: [Movie] {
        return library.allMovies.filter { $0.canPlay && $0.available }
    }

    private var missing: Int {
        return playable.filter { !offline.have.contains($0.id) }.count
    }

    private var cannotPlay: Int {
        return library.allMovies.filter { !$0.canPlay }.count
    }

    private var sizeText: String {
        return ByteCountFormatter.string(fromByteCount: offline.bytes, countStyle: .file)
    }

    private func prettyDate(_ iso: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        guard let d = f.date(from: iso) else { return iso }
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .short
        return out.string(from: d)
    }

    private func downloadAll() {
        if library.access.needsPass && !library.access.active {
            showPass = true
            return
        }
        offline.download(library.allMovies, session: session)
    }

    var body: some View {
        NavigationStack {
            List {
                if session.sessionExpired {
                    Section(footer: Text("The PC did not accept the saved sign-in. Your saved movies still play. Sign in again when the PC is open.")) {
                        Button("Sign in again") {
                            session.signOut()
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                Section {
                    row("Name", session.name)
                    row("User name", session.username)
                    row("Pass", passText)
                    if library.access.needsPass {
                        Button("Get a pass") { showPass = true }
                    }
                }
                .listRowBackground(Theme.card)

                Section(header: Text("Movies on this iPhone"),
                        footer: Text("Do this on your home Wi-Fi with CineVault open on the PC. Keep this app open while it downloads (the screen stays on). Saved movies play without the PC.")) {
                    row("Saved", String(offline.have.count) + " of " + String(playable.count) + " movies")
                    row("Space used", sizeText)
                    if offline.running {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(offline.currentTitle + "  (" + String(offline.done + 1) + " of " + String(offline.total) + ")")
                                .font(.footnote)
                                .foregroundColor(.white)
                            ProgressView(value: offline.fraction).tint(Theme.accent)
                        }
                        Button("Stop downloading", role: .destructive) { offline.stop() }
                    } else {
                        Button("Download all movies to this iPhone") { downloadAll() }
                            .disabled(library.offline || missing == 0)
                    }
                    if let m = offline.message, !offline.running {
                        Text(m).font(.footnote).foregroundColor(Theme.muted)
                    }
                    if cannotPlay > 0 {
                        Text(String(cannotPlay) + " movies are in a format the app cannot play.")
                            .font(.footnote)
                            .foregroundColor(Theme.muted)
                    }
                    if !offline.have.isEmpty && !offline.running {
                        Button("Delete all downloads", role: .destructive) { confirmDelete = true }
                    }
                }
                .listRowBackground(Theme.card)

                Section(header: Text("PC")) {
                    row("Address", session.baseURL)
                    Button("Refresh movie list") {
                        Task {
                            await library.load(session)
                            if !library.offline {
                                await offline.syncImages(library.allMovies, session: session)
                            }
                        }
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    Button("Sign out", role: .destructive) {
                        session.signOut()
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Account")
            .sheet(isPresented: $showPass) {
                PassView()
            }
            .confirmationDialog("Delete all movies saved on this iPhone?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete all downloads", role: .destructive) {
                    offline.removeAll()
                    Task { await library.load(session) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.white)
            Spacer()
            Text(value)
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.trailing)
        }
    }
}
