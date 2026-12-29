import ActivityKit
import Foundation

/// What the app tells the Dynamic Island.
struct QuestionActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the microphone went on. Nothing during the short moment before that.
        var since: Date?
    }
    let id: String
}
