import SwiftUI
import WidgetKit

/// Three approved families. WidgetKit owns sizing, backgrounds, tinting and privacy redaction.
struct WidgetSummaryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let presentation: WidgetPresentation

    private var foreground: Color {
        family == .accessoryCircular || renderingMode != .fullColor || !showsBackground ? .primary : .white
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                progress
                    .accessibilityLabel(presentation.progressAccessibilityLabel)
            case .systemMedium:
                medium
            default:
                small
            }
        }
        .foregroundStyle(foreground)
        .widgetURL(WidgetRoute.today.url)
        .containerBackground(for: .widget) {
            if family != .accessoryCircular {
                WidgetSummaryBackground()
            }
        }
    }

    private var small: some View {
        VStack(spacing: 6) {
            progress
                .frame(maxHeight: .infinity)
            if presentation.isAvailable {
                if presentation.isUnknown {
                    Text("Hydration unknown").font(.caption)
                }
                Text(presentation.goal ?? "")
                    .font(.subheadline)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .privacySensitive()
            } else {
                Text(WidgetPresentation.updateMessage)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.homeAccessibilityLabel)
        .accessibilityHint("Opens Today")
        .privacySensitive(presentation.isAvailable)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            progress
                .frame(maxWidth: 112)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    if presentation.isAvailable {
                        if presentation.isUnknown {
                            Text("Hydration unknown").font(.subheadline.weight(.semibold))
                        }
                        Text(presentation.goal ?? "").font(.subheadline)
                        Text(presentation.remaining ?? "")
                            .font(presentation.isUnknown ? .caption : .headline)
                    } else {
                        Text(WidgetPresentation.updateMessage).font(.headline)
                    }
                }
                .lineLimit(2).minimumScaleFactor(0.75)
                .privacySensitive(presentation.isAvailable)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(presentation.homeAccessibilityLabel)
                .accessibilityHint("Opens Today")

                Link(destination: WidgetRoute.addDrink.url) {
                    Text("+ Add Drink")
                        .font(.subheadline)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(foreground.opacity(0.18), in: Capsule())
                }
                .accessibilityLabel("Add Drink")
                .accessibilityHint("Opens or resumes your drink form")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var progress: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                if presentation.isAvailable {
                    Circle().stroke(foreground.opacity(0.35), lineWidth: side * 0.065)
                    if let fraction = presentation.ringFraction, fraction > 0 {
                        Circle().trim(from: 0, to: fraction)
                            .stroke(foreground, style: StrokeStyle(lineWidth: side * 0.065, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                    }
                    Text(presentation.percentage)
                        .font(.system(size: side * 0.29, weight: .medium, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.35)
                        .padding(side * 0.12)
                } else {
                    Image("WidgetWaterDrop")
                        .renderingMode(.template)
                        .resizable().scaledToFit()
                        .frame(width: side * 0.5, height: side * 0.65)
                }
            }
            .frame(width: side * 0.92, height: side * 0.92)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .privacySensitive(presentation.isAvailable)
        .accessibilityElement(children: .ignore)
    }
}

/// Uses the approved colour direction with sufficient shading behind small white text.
struct WidgetSummaryBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        LinearGradient(colors: [Color(red: 0.43, green: 0.17, blue: 0.80),
                                Color(red: 0.91, green: 0.65, blue: 0.54)],
                       startPoint: .top, endPoint: .bottom)
            .overlay(.black.opacity(contrast == .increased ? 0.5 : colorScheme == .dark ? 0.42 : 0.35))
    }
}

#Preview(as: .systemSmall) {
    WateredWidget()
} timeline: {
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 520)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 2300)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: nil)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 0)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: -200)
    WidgetTimelinePolicy.placeholder(at: .now)
}

#Preview(as: .systemMedium) {
    WateredWidget()
} timeline: {
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 520)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 2300)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: nil)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 0)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: -200)
    WidgetTimelinePolicy.placeholder(at: .now)
}

#Preview(as: .accessoryCircular) {
    WateredWidget()
} timeline: {
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 520)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 2300)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: nil)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: 0)
    WidgetTimelinePolicy.preview(at: .now, calendar: .current, hydration: -200)
    WidgetTimelinePolicy.placeholder(at: .now)
}
