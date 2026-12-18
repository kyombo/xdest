import Foundation
import SwiftUI
import Security

enum APIError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let m):
            return m
        }
    }
}


/// The password is kept in the iPhone Keychain so the app can sign in again by itself.
enum KeychainPassword {
    private static let service = "com.cinevault.app.password"

    private static func query() -> [String: Any] {
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "cinevault"]
    }

    static func save(_ value: String) {
        SecItemDelete(query() as CFDictionary)
        if value.isEmpty { return }
        var q = query()
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func load() -> String {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let d = out as? Data, let t = String(data: d, encoding: .utf8) {
            return t
        }
        return ""
    }
}

/// Who is signed in and which PC the app talks to.
@MainActor
final class Session: ObservableObject {
    @Published var baseURL: String
    @Published var token: String
    @Published var name: String
    @Published var username: String
    @Published var isAdmin: Bool
    @Published var sessionExpired = false     // the PC no longer accepts the saved sign-in and the saved password did not work

    init() {
        baseURL = UserDefaults.standard.string(forKey: "cv.base") ?? ""
        token = UserDefaults.standard.string(forKey: "cv.token") ?? ""
        name = UserDefaults.standard.string(forKey: "cv.name") ?? ""
        username = UserDefaults.standard.string(forKey: "cv.user") ?? ""
        isAdmin = UserDefaults.standard.bool(forKey: "cv.admin")
    }

    var signedIn: Bool {
        return !token.isEmpty && !baseURL.isEmpty
    }

    /// "192.168.1.20" -> "http://192.168.1.20:8750"
    static func normalize(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") {
            t.removeLast()
        }
        if t.isEmpty { return "" }
        if !t.contains("://") {
            t = "http://" + t
            let host = String(t.dropFirst(7))
            if !host.contains(":") {
                t += ":8750"
            }
        }
        return t
    }

    /// Only when the person presses "Sign out". The app never signs out by itself.
    func signOut() {
        token = ""
        sessionExpired = false
        UserDefaults.standard.set("", forKey: "cv.token")
        KeychainPassword.save("")
    }

    /// The PC refused the saved sign-in (for example after a very long time): sign in again with the saved password.
    private func relogin() async -> Bool {
        let pw = KeychainPassword.load()
        if pw.isEmpty || username.isEmpty || baseURL.isEmpty { return false }
        do {
            let r: LoginResponse = try await request("/api/login", method: "POST",
                                                     body: ["username": username, "password": pw], expireOn401: false)
            accept(token: r.token, name: r.name, username: r.username, admin: r.admin)
            sessionExpired = false
            return true
        } catch {
            return false
        }
    }

    private func accept(token t: String, name n: String, username u: String, admin a: Bool) {
        token = t
        name = n
        username = u
        isAdmin = a
        UserDefaults.standard.set(baseURL, forKey: "cv.base")
        UserDefaults.standard.set(t, forKey: "cv.token")
        UserDefaults.standard.set(n, forKey: "cv.name")
        UserDefaults.standard.set(u, forKey: "cv.user")
        UserDefaults.standard.set(a, forKey: "cv.admin")
    }

    func login(address: String, username u: String, password: String) async throws {
        let base = Session.normalize(address)
        if base.isEmpty { throw APIError.message("Type the address shown in CineVault on your PC (the iPhone button).") }
        baseURL = base
        token = ""
        let r: LoginResponse = try await request("/api/login", method: "POST",
                                                 body: ["username": u, "password": password], expireOn401: false)
        accept(token: r.token, name: r.name, username: r.username, admin: r.admin)
        KeychainPassword.save(password)
        sessionExpired = false
    }

    func register(address: String, name n: String, username u: String, password: String, phone: String) async throws {
        let base = Session.normalize(address)
        if base.isEmpty { throw APIError.message("Type the address shown in CineVault on your PC (the iPhone button).") }
        baseURL = base
        token = ""
        let r: LoginResponse = try await request("/api/register", method: "POST",
                                                 body: ["name": n, "username": u, "password": password, "phone": phone], expireOn401: false)
        accept(token: r.token, name: r.name, username: r.username, admin: r.admin)
        KeychainPassword.save(password)
        sessionExpired = false
    }

    // MARK: requests

    func send(_ path: String, method: String, body: [String: Any]?, expireOn401: Bool, retried: Bool = false) async throws -> Data {
        guard let url = URL(string: baseURL + path) else {
            throw APIError.message("The PC address is not valid.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.httpMethod = method
        if !token.isEmpty {
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let received: (Data, URLResponse)
        do {
            received = try await URLSession.shared.data(for: req)
        } catch {
            throw APIError.message("Cannot reach the PC. Check that CineVault is open on the PC, that the phone is on the same Wi-Fi, and that the address is right.")
        }
        guard let http = received.1 as? HTTPURLResponse else {
            throw APIError.message("No answer from the PC.")
        }
        if http.statusCode >= 200 && http.statusCode < 300 {
            return received.0
        }
        var msg = "The PC answered with error \(http.statusCode)."
        if let obj = try? JSONSerialization.jsonObject(with: received.0) as? [String: Any],
           let m = obj["error"] as? String {
            msg = m
        }
        if http.statusCode == 401 && expireOn401 && !token.isEmpty {
            if !retried, await relogin() {
                return try await send(path, method: method, body: body, expireOn401: expireOn401, retried: true)
            }
            sessionExpired = true      // stay signed in: saved movies keep playing; Account offers "Sign in again"
        }
        throw APIError.message(msg)
    }

    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil, expireOn401: Bool = true) async throws -> T {
        let data = try await send(path, method: method, body: body, expireOn401: expireOn401)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.message("The PC answered in a way the app does not understand. Update CineVault on the PC to the newest version.")
        }
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        return try await request(path)
    }

    func post<T: Decodable>(_ path: String, _ body: [String: Any]) async throws -> T {
        return try await request(path, method: "POST", body: body)
    }

    /// A request whose answer does not matter (progress, My List, view counter).
    func postQuiet(_ path: String, _ body: [String: Any]) {
        Task {
            _ = try? await self.send(path, method: "POST", body: body, expireOn401: false)
        }
    }

    // MARK: addresses of pictures and videos

    func imageURL(id: Int, wide: Bool) -> URL? {
        let kind = wide ? "wide" : "poster"
        return URL(string: baseURL + "/api/img/" + String(id) + "/" + kind + "?t=" + token)
    }

    func streamURL(id: Int) -> URL? {
        return URL(string: baseURL + "/api/stream/" + String(id) + "?t=" + token)
    }
}
