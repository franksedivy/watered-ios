import SwiftUI

/// Permission inspection only; grants do not enable export or change sync preferences.
struct HealthPermissionsView: View {
    let authorization: HealthAuthorizationController
    var analytics: any AnalyticsClient = NoOpAnalyticsClient()

    var body: some View {
        Form {
            HealthPermissionsSection(authorization: authorization, analytics: analytics)
        }
        .navigationTitle("Apple Health permissions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shared permission controls; system grants remain independent of the app's sync preference.
/// Only Review permissions may prompt. Existing decisions receive Health-app recovery guidance.
struct HealthPermissionsSection: View {
    let authorization: HealthAuthorizationController
    let analytics: any AnalyticsClient
    @Environment(\.colorScheme) private var colorScheme
    /// Guards the existing property-free event across redraws and returning from Health.
    @State private var hasReportedOpen = false

    var body: some View {
        Section {
            permissionRow("Water", type: .water)
            permissionRow("Caffeine", type: .caffeine)
            permissionRow("Alcoholic beverages", type: .alcohol)

            HealthPermissionReviewButton(authorization: authorization, analytics: analytics)

            if let error = authorization.requestError {
                Label(errorMessage(for: error), systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Write permissions")
        }
        .onAppear {
            authorization.refreshAuthorization()
            if !hasReportedOpen {
                hasReportedOpen = true
                analytics.track(.appleHealthPermissionsOpened)
            }
        }
    }

    private func permissionRow(_ title: String, type: HealthWriteType) -> some View {
        LabeledContent {
            Text(statusLabel(for: authorization.statuses[type]))
                .foregroundStyle(statusColor(for: authorization.statuses[type]))
                .multilineTextAlignment(.trailing)
        } label: {
            Text(title)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(statusLabel(for: authorization.statuses[type]))
        .accessibilityIdentifier("healthPermission-\(type.rawValue)")
    }

    /// Green and amber remain readable in both appearances; text also names each state.
    private func statusColor(for status: HealthWriteAuthorization?) -> Color {
        switch status {
        case .authorized:
            return colorScheme == .dark
                ? Color(red: 0.39, green: 0.85, blue: 0.55)
                : Color(red: 0.09, green: 0.44, blue: 0.24)
        case .denied:
            return colorScheme == .dark
                ? Color(red: 1, green: 0.77, blue: 0.36)
                : Color(red: 0.54, green: 0.34, blue: 0)
        default:
            return .secondary
        }
    }

    private func statusLabel(for status: HealthWriteAuthorization?) -> String {
        switch status {
        case .authorized: return "Allowed"
        case .denied: return "Not allowed"
        case .notDetermined: return "Not requested"
        case .unavailable: return "Unavailable"
        case .unknown: return "Unknown"
        case nil: return "Checking…"
        }
    }

    private func errorMessage(for error: HealthAuthorizationError) -> String {
        switch error {
        case .unavailable:
            return "Apple Health is unavailable on this device. You can still log drinks in Watered."
        case .restricted:
            return "Health access is restricted on this device. Check device restrictions or contact its administrator. You can still log drinks in Watered."
        case .requestFailed:
            return "Couldn’t complete the permission request. Try again. You can still log drinks in Watered."
        case .requestInProgress:
            return "A permission request is already in progress. Finish that request before trying again."
        }
    }
}

/// The same explicit permission action is available from settings and affected drinks.
struct HealthPermissionReviewButton: View {
    let authorization: HealthAuthorizationController
    let analytics: any AnalyticsClient
    var types: Set<HealthWriteType> = Set(HealthWriteType.allCases)
    var retryIfGranted = false
    var afterReview: () -> Void = {}
    @State private var isShowingHealthGuidance = false
    @State private var healthGuidanceMessage = ""

    var body: some View {
        Button(authorization.isRequesting ? "Requesting permissions…" : "Review permissions") {
            analytics.track(.appleHealthPermissionsReviewTapped)
            authorization.refreshAuthorization()
            let statuses = types.compactMap { authorization.statuses[$0] }
            if statuses.contains(.notDetermined) {
                Task {
                    await authorization.requestAuthorizationFromUserAction()
                    afterReview()
                }
            } else if statuses.allSatisfy({ $0 == .authorized }) && retryIfGranted {
                afterReview()
            } else {
                if statuses.contains(.unavailable) {
                    healthGuidanceMessage = "Apple Health is unavailable on this device. You can still log drinks in Watered."
                } else if statuses.contains(.unknown) {
                    healthGuidanceMessage = "Watered couldn’t determine your permissions. Check Watered’s permissions in the Health app."
                } else {
                    healthGuidanceMessage = "Open Health, tap your profile picture, then Apps → Watered to change which data Watered can write."
                }
                isShowingHealthGuidance = true
            }
        }
        .accessibilityIdentifier("healthReviewPermissions")
        .disabled(authorization.isRequesting)
        .alert("Apple Health permissions", isPresented: $isShowingHealthGuidance) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(healthGuidanceMessage)
        }
    }
}

#Preview("Mixed permissions") {
    NavigationStack {
        HealthPermissionsView(authorization: HealthAuthorizationController(
            client: FakeHealthKitClient(statuses: [
                .water: .authorized, .caffeine: .denied, .alcohol: .notDetermined
            ])
        ))
    }
}

#Preview("Unavailable") {
    NavigationStack {
        HealthPermissionsView(authorization: HealthAuthorizationController(
            client: FakeHealthKitClient()
        ))
    }
}
