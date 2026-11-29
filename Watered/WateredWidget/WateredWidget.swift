import SwiftUI
import WidgetKit

// Infrastructure shell only. Rendering, rollover timelines and publication triggers belong to #191.
private struct SummaryEntry: TimelineEntry {
    let date: Date
    let summary: WidgetSummaryReadResult
}

private struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: .now, summary: .unavailable)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        completion(Timeline(entries: [context.isPreview ? placeholder(in: context) : entry()], policy: .never))
    }

    private func entry() -> SummaryEntry {
        let now = Date.now
        return SummaryEntry(date: now, summary: WidgetSummaryReader.production().read(at: now, calendar: .current))
    }
}

@main
struct WateredWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WateredSummary", provider: SummaryProvider()) { _ in
            Image(systemName: "drop.fill")
                .accessibilityLabel("Open Watered to update")
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Watered")
        .description("Your daily hydration progress.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
        .disfavoredLocations([.standBy, .carPlay], for: [.systemSmall])
        .disfavoredLocations([.iPhoneWidgetsOnMac], for: [.systemSmall, .systemMedium])
    }
}
