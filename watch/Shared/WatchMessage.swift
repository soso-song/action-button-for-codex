import Foundation

/// What the watch and the iPhone say to each other. The iPhone only passes things on:
/// the watch keeps the recording until the Mac has it, and the Mac keeps the answer.
enum WatchCall: Codable {
    case piece(id: String, start: Int, total: Int, bytes: Data)
    /// `kept` is true while the watch still has the recording.
    case status(id: String, kept: Bool)
    case cancel(id: String)

    /// Bytes of sound in one piece. A message can carry about 64 KB in all.
    static let limit = 44 * 1024
}

enum WatchReply: Codable, Equatable {
    /// The iPhone needs the recording from this byte on.
    case send(from: Int)
    case sending, waiting
    case answer(String), problem(String)
}

extension Encodable {
    var packed: Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try? encoder.encode(self)
    }
}

extension Decodable {
    init?(packed: Data) {
        guard let value = try? PropertyListDecoder().decode(Self.self, from: packed) else { return nil }
        self = value
    }
}
