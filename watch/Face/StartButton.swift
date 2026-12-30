import SwiftUI
import WidgetKit

/// A button for the watch face and the Smart Stack. One tap opens the app and starts recording.
@main struct StartButton: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "start", provider: Always()) { _ in StartLabel() }
            .configurationDisplayName("Ask")
            .description("Starts recording a question.")
            .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular])
    }
}

private struct StartLabel: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        HStack {
            Image(systemName: "mic.fill").font(.title2).foregroundStyle(.mint).widgetAccentable()
            if family == .accessoryRectangular { Text("Ask").font(.headline) }
        }
        .accessibilityElement().accessibilityLabel("Ask")
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(StartLink.url)
    }
}

private struct Now: TimelineEntry { let date = Date() }

private struct Always: TimelineProvider {
    func placeholder(in context: Context) -> Now { Now() }
    func getSnapshot(in context: Context, completion: @escaping (Now) -> Void) { completion(Now()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Now>) -> Void) {
        completion(Timeline(entries: [Now()], policy: .never))
    }
}
