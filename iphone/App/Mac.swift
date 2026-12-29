import CryptoKit
import Foundation
import Link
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
enum Connection {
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

enum Trouble: LocalizedError {
    case microphone, liveActivities, setup, busy, capture, interrupted, silence, unsure, lost
    var errorDescription: String? {
        switch self {
        case .microphone: String(localized: "Allow the microphone for Action Button in Settings.")
        case .liveActivities: String(localized: "Allow Live Activities for Action Button in Settings.")
        case .setup: String(localized: "Open Action Button once to connect it to your Mac.")
        case .busy: String(localized: "The last question is still on its way.")
        case .capture: String(localized: "The microphone did not start, so nothing was sent. Pause the video or end the call, then try again.")
        case .interrupted: String(localized: "The recording broke off, so nothing was sent.")
        case .silence: String(localized: "Nothing was recorded, so nothing was sent.")
        case .unsure: String(localized: "The connection broke off while sending. Look in the chat on your Mac before you ask again.")
        case .lost: String(localized: "Your Mac no longer has this question. Look in the chat before you ask again.")
        }
    }

    /// What to tell the person about a failed call.
    static func text(for error: Error) -> String {
        switch error as? LinkError {
        case .unreachable: String(localized: "Your Mac can't be reached. Check that it is awake and on the same network as this iPhone.")
        case .wrongMac: String(localized: "This is not the Mac the app was built for. Run ./setup phone on your Mac again.")
        case .notPaired: String(localized: "Your Mac doesn't know this iPhone yet. Run ./setup phone on your Mac.")
        default: error is Trouble ? error.localizedDescription : String(localized: "The connection to your Mac broke off.")
        }
    }
}
