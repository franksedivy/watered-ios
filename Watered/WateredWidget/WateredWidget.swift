import SwiftUI
import WidgetKit

extension WidgetTimelinePolicy.Entry: TimelineEntry {}

/// Gallery snapshots use fixtures. Only live requests may read the shared cache.
private struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetTimelinePolicy.Entry {
        wateredLog("Widget provider: system placeholder requested.")
        return WidgetTimelinePolicy.placeholder(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetTimelinePolicy.Entry) -> Void) {
        let now = Date.now
        wateredLog(context.isPreview ? "Widget provider: gallery snapshot requested." : "Widget provider: live snapshot requested.")
        completion(context.isPreview ? WidgetTimelinePolicy.preview(at: now, calendar: .current)
                   : entries(at: now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetTimelinePolicy.Entry>) -> Void) {
        let now = Date.now
        wateredLog("Widget provider: timeline requested.")
        if context.isPreview {
            completion(Timeline(entries: [WidgetTimelinePolicy.preview(at: now, calendar: .current)], policy: .never))
        } else {
            completion(Timeline(entries: entries(at: now), policy: .atEnd))
        }
    }

    private func entries(at now: Date) -> [WidgetTimelinePolicy.Entry] {
        WidgetTimelinePolicy.entries(at: now, calendar: .current) {
            WidgetSummaryReader.production().read(at: $0, calendar: $1, allowingDayRollover: true)
        }
    }
}

@main
struct WateredWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetTimelinePolicy.kind, provider: SummaryProvider()) { entry in
            WidgetSummaryView(presentation: WidgetPresentation(entry.currentSummary(at: .now, calendar: .current)))
        }
        .configurationDisplayName("Watered")
        .description("Your daily hydration progress.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
        .disfavoredLocations([.standBy, .carPlay], for: [.systemSmall])
        .disfavoredLocations([.iPhoneWidgetsOnMac], for: [.systemSmall, .systemMedium])
    }
}
