import CryptoKit
import Foundation
import Security

/// This iPhone's own key. The private half never leaves the keychain.
enum Identity {
    private static let entry: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "actionbutton.codex",
        kSecAttrAccount as String: "iphone-key"
    ]

    static func key(create: Bool = false) throws -> Curve25519.Signing.PrivateKey {
        var query = entry
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
            return try Curve25519.Signing.PrivateKey(rawRepresentation: data)
        }
        guard status == errSecItemNotFound, create else { throw LinkError.notPaired }
        let key = Curve25519.Signing.PrivateKey()
        query = entry
        // Still readable while the iPhone is locked, so an answer can arrive then.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecValueData as String] = key.rawRepresentation
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw LinkError.notPaired }
        return key
    }

    /// Writes the public half where `./setup phone` on the Mac picks it up.
    @discardableResult static func prepare() throws -> String {
        let text = MacLink.publicKey(of: try key(create: true))
        try text.write(to: URL.documentsDirectory.appending(path: "iphone.pub"), atomically: true, encoding: .utf8)
        return text
    }
}

/// What the app sends. mac/service.py describes every field.
struct Request: Encodable {
    let action: String
    var id: String?
    var audioBytes: Int?
    var place: Place?
    var pictures: [Picture]?
    var waitMs: Int?
    var audio: Data?
    enum CodingKeys: String, CodingKey { case action, id, audioBytes, place, pictures, waitMs }

    static func submit(_ id: String, audio: Data, place: Place?, pictures: [Picture]) -> Request {
        Request(action: "submit", id: id, audioBytes: audio.count, place: place,
                pictures: pictures.isEmpty ? nil : pictures, audio: audio)
    }

    /// Seconds to allow for this call. A long recording on a slow network needs more than a status check.
    func patience(header: Int) -> Int64 {
        action == "submit" ? 40 + Int64((header + (audio?.count ?? 0)) / (96 * 1024)) : 30 + Int64((waitMs ?? 0) / 1000)
    }
}

struct Reply: Decodable, Equatable {
    let state: String
    var id: String?
    var answer: String?
    var message: String?
    var missing: Bool?
}

/// Which Mac to call. `./setup` writes this file before it builds the app.
enum MacConnection {
    private struct Mac: Decodable {
        let hosts: [String], port: Int, user: String, key: String
    }

    static func send(_ request: Request) async throws -> Reply {
        guard let file = Bundle.main.url(forResource: "Mac", withExtension: "plist", subdirectory: "Generated")
        else { throw LinkError.notPaired }
        let mac = try PropertyListDecoder().decode(Mac.self, from: Data(contentsOf: file))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let header = try encoder.encode(request) + Data([10])
        let bytes = try await MacLink(hosts: mac.hosts, port: mac.port, user: mac.user, hostKey: mac.key)
            .exchange(header, body: request.audio, key: Identity.key(), patience: request.patience(header: header.count))
        return try JSONDecoder().decode(Reply.self, from: bytes)
    }
}
