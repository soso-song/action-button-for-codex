import Foundation

/// What can go wrong, in the words people read.
enum Trouble: LocalizedError {
    case microphone, liveActivities, setup, busy, capture, interrupted, silence, unsure
    var errorDescription: String? {
        switch self {
        case .microphone: String(localized: "Open Action Button and allow the microphone.")
        case .liveActivities: String(localized: "Allow Live Activities for Action Button in Settings.")
        case .setup: String(localized: "Open Action Button once to connect it to your Mac.")
        case .busy: String(localized: "The last question is still on its way.")
        case .capture: String(localized: "The microphone did not start, so nothing was sent. Pause the video or end the call, then try again.")
        case .interrupted: String(localized: "The recording broke off, so nothing was sent.")
        case .silence: String(localized: "Nothing was recorded, so nothing was sent.")
        case .unsure: String(localized: "The connection broke off while sending. Look in the chat on your Mac before you ask again.")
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
