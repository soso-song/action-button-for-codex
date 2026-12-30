import AppIntents
import SwiftUI

@main struct WatchApp: App {
    @ObservedObject private var asker = WatchAsker.shared
    @Environment(\.scenePhase) private var phase
    init() { WatchAsker.shared.start() }

    var body: some Scene {
        WindowGroup {
            WatchView(asker: asker)
                .onOpenURL { if $0 == StartLink.url { asker.record() } }
                .onChange(of: phase, initial: true) { asker.active = phase == .active }
        }
        .backgroundTask(.watchConnectivity) { await WatchAsker.shared.takeWhatArrived() }
    }
}

/// For the Action button of an Apple Watch Ultra, and for Siri.
struct AskFromWatch: AppIntent {
    static let title: LocalizedStringResource = "Ask"
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @MainActor func perform() async throws -> some IntentResult {
        WatchAsker.shared.record()
        return .result()
    }
}

struct WatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskFromWatch(), phrases: ["Ask with \(.applicationName)"], shortTitle: "Ask", systemImageName: "waveform")
    }
}

private struct WatchView: View {
    @ObservedObject var asker: WatchAsker

    var body: some View {
        NavigationStack {
            switch asker.stage {
            case .idle: idle
            case .recording(let since): recording(since)
            case .sending, .waiting: waiting.toolbar { closing("Cancel") }
            case .settled(let reply): answer(reply).toolbar { closing("Done") }
            }
        }
        .tint(.mint)
        .alert(asker.message ?? "", isPresented: Binding { asker.message != nil } set: { _ in asker.message = nil }) {}
    }

    private var idle: some View {
        VStack(spacing: 10) {
            Button { asker.record() } label: {
                Image(systemName: "waveform").font(.system(size: 40, weight: .medium)).foregroundStyle(.black)
                    .frame(width: 100, height: 100).background(.mint.gradient, in: Circle())
            }
            .buttonStyle(.plain).accessibilityLabel("Ask")
            Text("Ask").font(.headline)
        }
    }

    private func recording(_ since: Date) -> some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "waveform", variableValue: asker.level).accessibilityLabel("Recording")
                Text(since, style: .timer).monospacedDigit().frame(width: 74, alignment: .leading)
            }
            .font(.title3).foregroundStyle(.red)
            Button { asker.finish(send: true) } label: { Text("Stop and Send").lineLimit(1).minimumScaleFactor(0.7) }
                .buttonStyle(.borderedProminent).tint(.red)
                .handGestureShortcut(.primaryAction)  // double tap: thumb and index finger, twice
            Button("Cancel") { asker.finish(send: false) }
        }
    }

    private var waiting: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(asker.stage == .waiting ? "Waiting for the answer" : "Sending to your Mac").font(.headline)
            Text(asker.away ? "Your iPhone can't be reached. Keep it nearby."
                 : asker.stage == .waiting ? "You can lower your wrist. Raise it again to see the answer." : "")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private func answer(_ reply: WatchReply) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                switch reply {
                case .answer(let text): AnswerBody(text, inApp: true)
                case .problem(let text): Label(text, systemImage: "exclamationmark.circle").font(.footnote)
                default: EmptyView()
                }
                Button("Ask", systemImage: "waveform") { asker.record() }
            }
            .scenePadding(.horizontal)
        }
        .privacySensitive()
    }

    private func closing(_ name: LocalizedStringKey) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(name, systemImage: "xmark") { asker.close() }.tint(.gray).foregroundStyle(.white)
        }
    }
}
