import SwiftUI
import WidgetKit

extension WidgetTimelinePolicy.Entry: TimelineEntry {}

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
            WidgetSummaryReader.production().read(at: $0, calendar: $1)
        }
    }
}

/// Minimal state rendering for the timeline integration; finished layouts and links are #192.
private struct SummaryStateView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetTimelinePolicy.Entry

    var body: some View {
        Group {
            switch entry.currentSummary(at: .now, calendar: .current) {
            case .unavailable:
                VStack {
                    Image("WidgetWaterDrop")
                        .renderingMode(family == .accessoryCircular ? .template : .original)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 56, maxHeight: 56)
                    if family != .accessoryCircular { Text("Open Watered to update") }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Open Watered to update")
            case .available(let summary):
                if let progress = summary.progressFraction {
                    Text(max(0, progress), format: .percent.precision(.fractionLength(0)))
                        .privacySensitive()
                } else {
                    Text("—")
                        .accessibilityLabel("Hydration progress unknown")
                        .privacySensitive()
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
}

@main
struct WateredWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetTimelinePolicy.kind, provider: SummaryProvider()) { entry in
            SummaryStateView(entry: entry)
        }
        .configurationDisplayName("Watered")
        .description("Your daily hydration progress.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
        .disfavoredLocations([.standBy, .carPlay], for: [.systemSmall])
        .disfavoredLocations([.iPhoneWidgetsOnMac], for: [.systemSmall, .systemMedium])
    }
}
