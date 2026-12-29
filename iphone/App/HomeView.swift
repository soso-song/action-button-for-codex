import AVFoundation
import Photos
import SwiftUI

struct HomeView: View {
    static let usedKey = "shortcutUsed"
    @ObservedObject var model: VoiceModel
    @AppStorage(HomeView.usedKey) private var used = false
    @State private var microphone = AVAudioApplication.shared.recordPermission
    @State private var settings = false
    @Environment(\.scenePhase) private var phase
    private var ready: Bool { microphone == .granted && model.chat != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if ready { ask }
                    if !ready || !used { setup }
                }
                .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.vertical, 16)
            }
            .background(LinearGradient(colors: [Color.brand.opacity(0.07), Color(uiColor: .systemGroupedBackground)],
                                       startPoint: .top, endPoint: .bottom))
            .navigationTitle("Action Button").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Settings", systemImage: "slider.horizontal.3") { settings = true } }
        }
        .tint(.brand)
        .sheet(isPresented: $settings) { SettingsView(model: model) }
        .sheet(item: $model.answer) { AnswerPage(answer: $0) }
        .task(id: phase) {
            guard phase == .active else { return }
            microphone = AVAudioApplication.shared.recordPermission
            _ = try? Identity.prepare()  // without a key, the check below says what to do
            // Until the Mac has let this iPhone in, keep knocking.
            while !Task.isCancelled {
                if !model.busy, await model.check() { return }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    // Asking ---------------------------------------------------------------------------------

    private var ask: some View {
        VStack(spacing: 14) {
            Button(action: press) {
                ZStack {
                    ForEach(0..<3) { ring in
                        Circle().stroke(Color.brand.opacity(0.22 - Double(ring) * 0.05), lineWidth: 1)
                            .frame(width: CGFloat(166 + 25 * ring))
                            .scaleEffect(1 + model.level * Double(ring + 1) * 0.035)
                    }
                    Circle().fill(LinearGradient(colors: Color.brandGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 141, height: 141).shadow(color: .brand.opacity(0.28), radius: 16, y: 9)
                    if model.waiting {
                        ProgressView().tint(.white).scaleEffect(1.6)
                    } else {
                        Image(systemName: model.recording ? "arrow.up" : "waveform")
                            .font(.system(size: 52, weight: .medium)).foregroundStyle(.white)
                    }
                }
                .frame(height: 230).animation(.easeOut(duration: 0.15), value: model.level)
            }
            .buttonStyle(.plain).accessibilityLabel(title)
            .disabled(model.starting || model.waiting || model.turn?.fromShortcut == true)
            Text(title).font(.title2.bold())
            Text(model.message ?? model.connection ?? detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if model.busy, let turn = model.turn, !turn.fromShortcut {
                Button("Cancel", role: .cancel) { model.abandon(turn) }.buttonStyle(.glass)
            }
        }
    }

    private var title: LocalizedStringKey {
        if model.recording { return "Stop and Send" }
        if model.waiting { return "Waiting for the answer" }
        return "Ask"
    }

    private var detail: String {
        if model.turn?.fromShortcut == true { return String(localized: "This question came from the Action button. Its answer appears there.") }
        return model.chat.map { String(localized: "Questions go to “\($0)”") } ?? ""
    }

    private func press() {
        if model.recording, let turn = model.turn { return model.finish(turn.id, send: true) }
        Task { do { try await model.start() } catch { model.message = Trouble.text(for: error) } }
    }

    // Setting up -------------------------------------------------------------------------------

    private var setup: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Set up").font(.headline)
            Step(done: microphone == .granted, title: "Microphone",
                 detail: microphone == .denied ? "It is turned off for this app in Settings." : "It is on only while you ask a question.") {
                if microphone == .undetermined {
                    Button("Allow") { Task { _ = await AVAudioApplication.requestRecordPermission(); microphone = AVAudioApplication.shared.recordPermission } }
                } else if microphone == .denied {
                    Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                }
            }
            Step(done: model.chat != nil, title: "Your Mac",
                 detail: model.chat.map { "Questions go to “\($0)”" } ?? model.connection.map { "\($0)" }
                     ?? "Looking for it. Allow the local network if iOS asks.") {}
            Step(done: used, title: "Shortcut", detail: "Tap Add, then choose Shortcuts and Add Shortcut.") {
                if let file = Bundle.main.urls(forResourcesWithExtension: "shortcut", subdirectory: "Generated")?.first {
                    ShareLink("Add", item: file)
                }
            }
            Step(done: used, title: "Action button",
                 detail: "Open Settings > Action Button. Swipe to Shortcut, tap Choose a Shortcut and pick Action Button for Codex. Then hold the button. The first time, tap Allow.") {}
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26))
    }
}

private struct Step<Action: View>: View {
    let done: Bool
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @ViewBuilder let action: Action
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Color.green : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !done { action.buttonStyle(.bordered).controlSize(.small).buttonBorderShape(.capsule) }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: VoiceModel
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
                    Text("To use another chat, run ./setup mac --chat on your Mac.")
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

private struct AnswerPage: View {
    let answer: Answer
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                AnswerBody(answer.text, inApp: true).textSelection(.enabled).padding(20)
            }
            .navigationTitle("Answer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ShareLink(item: answer.text) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(.brand)
    }
}

extension Color {
    static let brand = Color(uiColor: UIColor { look in
        look.userInterfaceStyle == .dark ? UIColor(red: 0.35, green: 0.80, blue: 0.75, alpha: 1)
                                         : UIColor(red: 0.03, green: 0.48, blue: 0.48, alpha: 1)
    })
    static let brandGradient = [Color(red: 0.10, green: 0.65, blue: 0.62), Color(red: 0.03, green: 0.48, blue: 0.48),
                                Color(red: 0.02, green: 0.31, blue: 0.37)]
}
