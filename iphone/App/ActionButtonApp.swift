import SwiftUI

@main struct ActionButtonApp: App {
    init() { WatchRelay.shared.start() }

    var body: some Scene {
        WindowGroup { HomeView(model: .shared) }
    }
}
