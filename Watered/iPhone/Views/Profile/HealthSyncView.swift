import SwiftUI
import SwiftData

/// Presents opt-in, independent permissions and durable export progress in Profile.
///
/// Preference changes commit immediately through the existing coordinator, independently
/// of Profile's goal draft. Opening, toggling and retrying never request authorization;
/// the embedded permission section owns the explicit permission action.
/// Additional controls appear only when enabled; information and off-state cleanup
/// recovery remain accessible while disabled; the final row opens the information page.
struct HealthSyncView: View {
    let authorization: HealthAuthorizationController
    let coordinator: HealthExportCoordinator
    var analytics: any AnalyticsClient = NoOpAnalyticsClient()
    var entries: [DrinkEntry] = []
    var displayUnit: LiquidUnit = .milliliters
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    /// Last successfully read or committed preference, never inferred from Health grants.
    @State private var enabled = false
    @State private var lastSyncAt: Date?
    @State private var lastSyncSucceeded: Bool?
    let issues: HealthIssueRecords
    @State private var showingIssues = false
    /// Prevents edits until the persisted preference can be read.
    @State private var loaded = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle("Sync with Apple Health", isOn: Binding(get: { enabled }, set: setEnabled))
                    .disabled(!loaded)
                    .accessibilityIdentifier("healthSyncToggle")
                    .accessibilityHint("Sends new eligible drink estimates for the types you allow. Does not request permission.")
            } footer: {
                if loaded {
                    if let lastSyncAt, let lastSyncSucceeded {
                        let result = lastSyncSucceeded ? "Successful" : "Unsuccessful"
                        Text("Last sync on this iPhone · \(lastSyncAt.formatted(date: .abbreviated, time: .shortened)) · \(result)")
                            .accessibilityIdentifier("healthLastSync")
                    } else {
                        Text("No sync recorded on this iPhone yet.")
                    }
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                    Button("Reload status") { refresh() }
                }
            }

            if enabled {
                HealthPermissionsSection(authorization: authorization, analytics: analytics)
                #if DEBUG
                Section {
                    NavigationLink("Export status") {
                        HealthExportStatusView(coordinator: coordinator)
                    }
                    .accessibilityIdentifier("healthExportStatusLink")
                }
                #endif
            }

            let unread = issues.unreadCount
            let count = unread > 0 ? unread : issues.affectedCount
            if !issues.records.isEmpty {
                Section {
                    Button {
                        showingIssues = true
                    } label: {
                        HStack {
                            Label {
                                Text("Syncing issues")
                            } icon: {
                                Image(systemName: "heart.slash.fill").foregroundStyle(.orange)
                            }
                            Spacer()
                            HealthIssueBadge(count: count, isUnread: unread > 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(unread > 0
                        ? (count == 1 ? "1 affected drink" : "\(count) affected drinks")
                        : (count == 1 ? "1 unresolved drink" : "\(count) unresolved drinks"))
                    .accessibilityIdentifier("healthSyncIssuesLink")
                }
            }

            Section {
                NavigationLink("Privacy & information") {
                    HealthSyncInformationView()
                }
                .accessibilityIdentifier("healthSyncInformation")
            }
        }
        .navigationDestination(isPresented: $showingIssues) {
            HealthSyncIssuesView(coordinator: coordinator, authorization: authorization, analytics: analytics, entries: entries,
                                 displayUnit: displayUnit, issues: issues, container: modelContext.container)
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .onChange(of: coordinator.progressRevision) { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
    }

    /// Updates the displayed choice only after persistence succeeds; a failed save retains it.
    /// The coordinator decides whether eligible uploads or cleanup can run.
    private func setEnabled(_ value: Bool) {
        do {
            try coordinator.setEnabled(value, analytics: analytics)
            enabled = value
            errorMessage = nil
            refresh()
        } catch {
            errorMessage = "Could not save your sync preference. It has not changed."
        }
    }

    /// Reads a consistent presentation snapshot without touching Profile's pending settings.
    /// A failed read disables preference edits and offers recovery without resetting storage.
    private func refresh() {
        do {
            // Read committed preferences without retaining a stale model from another context.
            let context = ModelContext(modelContext.container)
            let preference = try context.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first
            enabled = preference?.isEnabled == true
            lastSyncAt = preference?.lastSyncAt
            lastSyncSucceeded = preference?.lastSyncSucceeded
            try issues.refresh(in: context)
            loaded = true
            errorMessage = nil
        } catch {
            loaded = false
            errorMessage = "Could not read sync status. No data has been reset."
        }
    }
}

extension HealthWriteType {
    /// User-facing quantity label; persisted type identifiers remain unchanged.
    var displayName: String {
        switch self {
        case .water: "Water"
        case .caffeine: "Caffeine"
        case .alcohol: "Alcoholic beverages"
        }
    }
}


/// Only the Syncing issues row retains a muted count after the list is visited.
struct HealthIssueBadge: View {
    let count: Int
    var isUnread = true

    var body: some View {
        if count > 0 {
            Text(count.formatted())
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(minWidth: 22, minHeight: 22)
                .background(isUnread ? Color.red : Color.gray, in: Capsule())
                .accessibilityHidden(true)
        }
    }
}
