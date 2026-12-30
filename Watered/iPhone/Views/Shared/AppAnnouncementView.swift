import SwiftUI

/// App-owned announcement content. Presentation does not schedule or dismiss messages.
struct AppAnnouncement: Equatable, Sendable {
    let title: String
    let message: String
    let systemImage: String
    var isDevelopmentBanner = false
}

private struct AppAnnouncementKey: EnvironmentKey {
    static let defaultValue: AppAnnouncement? = nil
}

extension EnvironmentValues {
    /// Optional announcement supplied by the app shell and presented below Today’s heading.
    var appAnnouncement: AppAnnouncement? {
        get { self[AppAnnouncementKey.self] }
        set { self[AppAnnouncementKey.self] = newValue }
    }
}

/// Floating notification-style card with wrapping text and one combined accessibility label.
struct AppAnnouncementView: View {
    static let cornerRadius: CGFloat = 26
    let announcement: AppAnnouncement
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: announcement.systemImage)
                .font(.title2)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(announcement.title).font(.headline)
                Text(announcement.message).font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: Self.cornerRadius).fill(Color(white: 0.12))
            } else {
                RoundedRectangle(cornerRadius: Self.cornerRadius).fill(.regularMaterial)
                    .environment(\.colorScheme, .dark)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(.white.opacity(0.2), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("appAnnouncement")
    }
}

#Preview {
    AppAnnouncementView(announcement: .init(title: "Development cloud",
        message: "Test history persists across launches. Apple Health is simulated.",
        systemImage: "icloud"))
        .padding()
        .background(.blue.gradient)
}
