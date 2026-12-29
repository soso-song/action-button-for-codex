import ActivityKit
import SwiftUI
import WidgetKit

/// The microphone in the Dynamic Island. Cancel and Stop and Send are on the shortcut's own card.
@main struct RecordingWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QuestionActivity.self) { context in
            HStack {
                Heading(on: context.state.recording)
                Spacer()
                if context.state.recording { Counter(start: context.attributes.start) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .activityBackgroundTint(.black.opacity(0.88)).foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Heading(on: context.state.recording) }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.recording { Counter(start: context.attributes.start) }
                }
            } compactLeading: {
                Microphone(on: context.state.recording)
            } compactTrailing: {
                if context.state.recording { Text("REC").font(.caption2.bold()).foregroundStyle(.red) }
            } minimal: {
                Microphone(on: context.state.recording)
            }
            .keylineTint(context.state.recording ? .red : .mint)
        }
    }
}

private struct Microphone: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "mic.fill" : "mic").foregroundStyle(on ? Color.red : .mint)
            .accessibilityLabel(on ? Text("Recording") : Text("Starting"))
    }
}

private struct Heading: View {
    let on: Bool
    var body: some View {
        HStack(spacing: 5) {
            Microphone(on: on)
            if on { Text("Recording").font(.headline).foregroundStyle(.red) }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

private struct Counter: View {
    let start: Date
    var body: some View {
        Text(start, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 54)
    }
}
