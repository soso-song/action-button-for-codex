import Foundation

/// How the button on the watch face tells the app to start recording. Only the app's own widget can open it.
enum StartLink {
    static let url = URL(string: "actionbutton://ask")!
}
