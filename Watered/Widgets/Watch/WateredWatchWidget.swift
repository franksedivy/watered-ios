import SwiftUI
import WidgetKit

// MARK: - Timeline

extension WidgetTimelinePolicy.Entry: TimelineEntry {}

private struct WatchSummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetTimelinePolicy.Entry {
        wateredLog("Watch | Complication | placeholder requested")
        return WidgetTimelinePolicy.placeholder(at: .now)
    }

    /// Keeps gallery previews independent of the person’s stored summary.
    ///
    /// - Parameters:
    ///   - context: WidgetKit request indicating whether this is a preview.
    ///   - completion: Receives a synthetic preview or the first live timeline entry.
    func getSnapshot(in context: Context, completion: @escaping (WidgetTimelinePolicy.Entry) -> Void) {
        wateredLog(context.isPreview
            ? "Watch | Complication | preview snapshot requested"
            : "Watch | Complication | live snapshot requested")
        completion(context.isPreview ? WidgetTimelinePolicy.preview(at: .now, calendar: .current) : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetTimelinePolicy.Entry>) -> Void) {
        wateredLog("Watch | Complication | timeline requested")
        completion(Timeline(entries: entries(), policy: .atEnd))
    }

    private func entries() -> [WidgetTimelinePolicy.Entry] {
        WidgetTimelinePolicy.entries(at: .now, calendar: .current) {
            WidgetSummaryReader.production().read(at: $0, calendar: $1, allowingDayRollover: true)
        }
    }
}

// MARK: - Widget Configuration

@main
struct WateredWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchComplicationPresentation.kind, provider: WatchSummaryProvider()) { entry in
            WatchComplicationView(presentation: WatchComplicationPresentation(
                entry.currentSummary(at: .now, calendar: .current)))
        }
        .configurationDisplayName("Watered")
        .description("Your daily hydration progress.")
        .supportedFamilies([.accessoryCircular])
    }
}

// MARK: - Complication View

/// A centred Watered drop inside the progress ring; VoiceOver retains the percentage.
struct WatchComplicationView: View {
    let presentation: WatchComplicationPresentation

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                Circle().stroke(.primary.opacity(0.3), lineWidth: side * 0.06)
                if let fraction = presentation.ringFraction, fraction > 0 {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(.primary, style: StrokeStyle(lineWidth: side * 0.06, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
                WatchComplicationDrop(fillFraction: presentation.dropFillFraction)
                    .frame(width: side * 0.3, height: side * 0.4)
            }
            .frame(width: side * 0.92, height: side * 0.92)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(WidgetRoute.today.url)
        .privacySensitive()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityHint("Opens Watch Today")
    }
}

// MARK: - Drop Geometry

/// Vector artwork keeps outlines sharp without adding bitmap archive cost.
private struct WatchComplicationDrop: View {
    let fillFraction: Double

    var body: some View {
        ZStack {
            ComplicationDropFill(fillFraction: fillFraction)
                .clipShape(ComplicationDropShape())
            ComplicationDropShape().stroke(lineWidth: 1.2)
        }
        .accessibilityHidden(true)
    }
}

/// A small static S-curve softens partial fills without changing their selected level.
private struct ComplicationDropFill: Shape {
    let fillFraction: Double

    func path(in rect: CGRect) -> Path {
        guard fillFraction > 0 else { return Path() }
        guard fillFraction < 1 else { return Path(rect) }
        let level = rect.maxY - rect.height * fillFraction
        let bend = rect.height * 0.18
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: level))
        path.addCurve(to: CGPoint(x: rect.maxX, y: level),
                      control1: CGPoint(x: rect.minX + rect.width * 0.35, y: level - bend),
                      control2: CGPoint(x: rect.minX + rect.width * 0.65, y: level + bend))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct ComplicationDropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: w * 0.5, y: 0))
        path.addCurve(to: CGPoint(x: w, y: h * 0.65),
                      control1: CGPoint(x: w * 0.62, y: h * 0.25),
                      control2: CGPoint(x: w, y: h * 0.44))
        path.addCurve(to: CGPoint(x: w * 0.5, y: h),
                      control1: CGPoint(x: w, y: h * 0.86),
                      control2: CGPoint(x: w * 0.78, y: h))
        path.addCurve(to: CGPoint(x: 0, y: h * 0.65),
                      control1: CGPoint(x: w * 0.22, y: h),
                      control2: CGPoint(x: 0, y: h * 0.86))
        path.addCurve(to: CGPoint(x: w * 0.5, y: 0),
                      control1: CGPoint(x: 0, y: h * 0.44),
                      control2: CGPoint(x: w * 0.38, y: h * 0.25))
        path.closeSubpath()
        return path
    }
}

// MARK: - Preview

#Preview(as: .accessoryCircular) {
    WateredWatchWidget()
} timeline: {
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 0)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 500)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 1000)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 1500)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 2000)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 2600)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: nil)
    WidgetTimelinePolicy.placeholder(at: .now)
}
