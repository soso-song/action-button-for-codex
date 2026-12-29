import Photos
import SwiftUI

/// Which chat answers, and what may go along with a question.
struct SettingsView: View {
    @ObservedObject var model: Asker
    @ObservedObject private var place = PlaceFinder.shared
    @AppStorage(PictureCollector.photosKey) private var photos = false
    @AppStorage(PictureCollector.screensKey) private var screens = false
    @AppStorage(PlaceFinder.key) private var sharesPlace = false
    @State private var library = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Chat", value: model.chat ?? "–")
                    if let connection = model.connection { Text(connection).foregroundStyle(.secondary) }
                    Button("Check the connection") { Task { await model.check() } }
                } header: {
                    Text("Your Mac")
                } footer: {
                    Text("To use another chat, run ./setup mac --chat NAME on your Mac.")
                }
                Section {
                    Toggle("Screenshots from the last 2 minutes", isOn: $screens)
                    Toggle("Photos from the last 2 minutes", isOn: $photos)
                    Toggle("Where you are", isOn: $sharesPlace)
                    if ((photos || screens) && ![.authorized, .notDetermined].contains(library)) || (sharesPlace && place.status == .denied) {
                        Link("Allow access in Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                } header: {
                    Text("Send along with a question")
                } footer: {
                    Text("All of this is optional. Pictures stay on your Mac for 30 minutes, and Codex opens them only when a question needs them. What it opens goes to OpenAI, like the question itself.")
                }
                Section {
                    if let file = Bundle.main.urls(forResourcesWithExtension: "shortcut", subdirectory: "Generated")?.first {
                        ShareLink("Add the shortcut again", item: file)
                    }
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .tint(.brand)
        .onChange(of: photos) { _, on in if on { askForPhotos() } }
        .onChange(of: screens) { _, on in if on { askForPhotos() } }
        .onChange(of: sharesPlace) { _, on in if on { place.askPermission() } }
    }

    private func askForPhotos() {
        Task { library = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
    }
}
