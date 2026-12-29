import ActivityKit
import Foundation

struct QuestionActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the microphone went on. Nothing during the short moment before that.
        var since: Date?
    }
    let id: String
}
