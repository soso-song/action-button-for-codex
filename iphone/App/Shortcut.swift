import AppIntents
import notify
import SwiftUI
import UIKit

// The three steps the shortcut runs. iOS allows a step about 30 seconds, so the shortcut
// records once and then repeats a short wait until the answer is there.

struct RecordQuestion: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record a question"
    static let description = IntentDescription("Records until you tap Stop and Send, then sends the recording to your Mac.")
    static var supportedModes: IntentModes { .background }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let model = VoiceModel.shared
        UserDefaults.standard.set(true, forKey: HomeView.usedKey)
        // Pressing the button again must never send what was said into the first recording.
        guard !model.busy else {
            let inApp = model.turn?.fromShortcut == false
            return .result(value: inApp ? ShortcutRun.shared.explain(Trouble.busy.localizedDescription) : "")
        }
        do {
            try await model.start(fromShortcut: true) {
                try await requestConfirmation(
                    actionName: .custom(acceptLabel: "Try Again", acceptAlternatives: [], denyLabel: "Cancel", denyAlternatives: []),
                    dialog: "The microphone did not start. Pause the video or end the call, then try again.")
            }
        } catch let trouble as Trouble {
            return .result(value: ShortcutRun.shared.explain(trouble.localizedDescription))
        } catch { return .result(value: "") }
        guard let turn = model.turn else { return .result(value: "") }
        let ticket = await ShortcutRun.shared.record(turn, model: model) {
            try await requestConfirmation(
                actionName: .custom(acceptLabel: "Stop and Send", acceptAlternatives: [], denyLabel: "Cancel", denyAlternatives: []),
                dialog: "Recording", showDialogAsPrompt: false, snippetIntent: ShowRecording())
        }
        return .result(value: ticket)
    }
}

/// The card itself. It can be told to look again, so it never says Recording after the microphone has gone off.
struct ShowRecording: SnippetIntent {
    static let title: LocalizedStringResource = "Recording"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult & ShowsSnippetView {
        .result(view: RecordingCard(started: VoiceModel.shared.recording ? VoiceModel.shared.turn?.began : nil))
    }
}

struct WaitForAnswer: AppIntent {
    static let title: LocalizedStringResource = "Wait for the answer"
    static var supportedModes: IntentModes { .background }
    @Parameter(title: "Ticket") var ticket: String
    static var parameterSummary: some ParameterSummary { Summary("Wait for the answer to \(\.$ticket)") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: await ShortcutRun.shared.step(ticket, model: .shared))
    }
}

struct ShowAnswer: AppIntent {
    static let title: LocalizedStringResource = "Show the answer"
    static var supportedModes: IntentModes { .background }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    @Parameter(title: "Ticket") var ticket: String
    static var parameterSummary: some ParameterSummary { Summary("Show the answer to \(\.$ticket)") }

    @MainActor func perform() async throws -> some IntentResult & ShowsSnippetView {
        guard let answer = ShortcutRun.shared.take(ticket, unlocked: Screen.unlocked)
        else { return .result() }
        return .result(view: AnswerCard(answer: answer))
    }
}

/// Keeps one question alive across the shortcut's separate steps.
@MainActor final class ShortcutRun {
    static let shared = ShortcutRun()
    private var current: Turn?
    private weak var model: VoiceModel?
    private var abandoned: Task<Void, Never>?
    private let gap: Duration

    init(gap: Duration = .seconds(45)) { self.gap = gap }

    /// `confirm` shows the card with Cancel and Stop and Send. Only the second one sends.
    func record(_ turn: Turn, model: VoiceModel, confirm: () async throws -> Void) async -> String {
        guard model.turn === turn, model.recording else { return "" }
        clear()
        self.model = model
        current = turn
        var send = false
        do {
            try Task.checkCancellation()
            try await withTaskCancellationHandler {
                try await confirm()
            } onCancel: {
                Task { @MainActor in model.finish(turn.id, send: false) }
            }
            send = !Task.isCancelled
        } catch {
            // Cancelled, dismissed or not shown. None of these allows sending.
        }
        guard current === turn else { return "" }
        model.finish(turn.id, send: send)
        // If the recording broke off, there is nothing to send, but there is something to say.
        guard send, turn.stopped || turn.outcome?.text != nil else {
            model.abandon(turn)
            clear()
            return ""
        }
        watchForGap(turn)
        return turn.id
    }

    /// Shows a problem the way an answer is shown, so the button never fails without a word.
    func explain(_ problem: String) -> String {
        let turn = Turn(id: UUID().uuidString.lowercased(), fromShortcut: true)
        turn.resolve(.problem(problem))
        clear()
        current = turn
        return turn.id
    }

    /// One short wait: "next" to be called again, "ready" when there is something to show, "end" otherwise.
    func step(_ ticket: String, model: VoiceModel, slice: Duration = .seconds(12),
              unlocked: @MainActor () -> Bool = { Screen.unlocked }) async -> String {
        let end = ContinuousClock.now.advanced(by: slice)
        if current == nil, !Task.isCancelled { current = model.pickUp(ticket) }
        guard let turn = current, turn.id == ticket else { return "end" }
        self.model = model
        abandoned?.cancel()
        await turn.waitForEnd(until: end)
        // On a locked iPhone, iOS closes the card at once and ends the shortcut. Hold the answer until it is unlocked.
        while turn.outcome?.text != nil, !unlocked(), ContinuousClock.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
        }
        guard current === turn else { return "end" }
        if Task.isCancelled {
            model.abandon(turn)
            clear()
            return "end"
        }
        watchForGap(turn)
        if turn.canKeepWaiting { return "next" }
        if turn.outcome?.text != nil, !turn.dismissed { return unlocked() ? "ready" : "next" }
        clear()
        return "end"
    }

    func take(_ ticket: String, unlocked: Bool) -> Answer? {
        guard let turn = current, turn.id == ticket, turn.outcome != nil else { return nil }
        defer { clear() }
        return turn.answer(unlocked: unlocked)
    }

    /// If iOS drops the shortcut between two steps, nobody is told. Don't keep waiting for it.
    private func watchForGap(_ turn: Turn) {
        abandoned?.cancel()
        abandoned = Task { [weak self, weak turn, gap] in
            do { try await Task.sleep(for: gap) } catch { return }
            guard !Task.isCancelled, let self, let turn, self.current === turn else { return }
            self.model?.abandon(turn)
            self.clear()
        }
    }

    private func clear() {
        abandoned?.cancel()
        abandoned = nil
        if let id = current?.id { model?.forget(id) }
        model = nil
        current = nil
    }
}

@MainActor enum Screen {
    private static let lock: Int32 = {
        var token: Int32 = 0
        notify_register_check("com.apple.springboard.lockstate", &token)
        return token
    }()

    /// False from the moment the iPhone locks. `isProtectedDataAvailable` alone notices it about ten seconds
    /// later, and never without a passcode.
    static var unlocked: Bool {
        var locked: UInt64 = 0
        notify_get_state(lock, &locked)
        return locked == 0 && UIApplication.shared.isProtectedDataAvailable
    }
}

private struct RecordingCard: View {
    let started: Date?
    var body: some View {
        HStack {
            if let started {
                Label("Recording", systemImage: "mic.fill").font(.headline).foregroundStyle(.red)
                Spacer()
                Text(started, style: .timer).monospacedDigit().foregroundStyle(.white)
                    .multilineTextAlignment(.trailing).frame(width: 82, alignment: .trailing)
            } else {
                Text(Trouble.interrupted.localizedDescription).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 18))
        .padding(6)
    }
}
