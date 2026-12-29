import ActivityKit
import Foundation

struct QuestionActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// False for the short moment before the microphone is on.
        var recording: Bool
    }
    let id: String
    let start: Date
}
