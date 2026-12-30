import SwiftData
import SwiftUI

/// Controls only the Watch installation. Permission prompts require a separate user action.
struct WatchHealthView: View {
    let history: ModelContainer
    @Environment(WatchHealthSession.self) private var session
    @Environment(\.scenePhase) private var phase
    @State private var issues = HealthIssueRecords()
    @State private var enabled = false
    @State private var loaded = false
    @State private var statuses: [HealthWriteType: HealthExportStatus] = [:]
    @State private var error: String?
    private var worker: HealthExportCoordinator? { session.writes?.worker }
    private var authorization: HealthAuthorizationController { session.authorization }

    var body: some View {
        List {
            Section {
                Toggle("Sync with Apple Health", isOn: Binding(get: { enabled }, set: setEnabled))
                    .disabled(!loaded)
            } footer: {
                Text("Only new drinks logged on this Watch can sync. Set up iPhone drinks separately.")
            }
            #if DEBUG && !targetEnvironment(simulator)
            DebugHealthStallSection()
            #endif
            if worker?.handoffFailed == true {
                Section {
                    Text("Some drinks were saved in Watered but couldn’t be queued for Apple Health. You don’t need to log them again.")
                }
            }
            if session.failed || error != nil || worker == nil {
                Section {
                    Text(error ?? "Health storage is unavailable. You can still log drinks.")
                    Button("Try again") {
                        session.retry(history: history)
                        refresh()
                    }
                }
            }
            if loaded {
                if enabled || issues.records.contains(where: \.needsPermission) {
                    permissions
                }
                if issues.pendingRemovals > 0 {
                    Text("Pending removals: \(issues.pendingRemovals)")
                }
                if !issues.records.isEmpty {
                    Section("Syncing issues") {
                        ForEach(issues.records, id: \.identity) { item in
                            issue(item)
                        }
                    }
                }
            }
            Section("Removing samples") {
                Text("This Watch can remove its samples even with sync off. If you lose the Watch or removal fails, check Health on iPhone. Match the Watered source, time and amount before deleting a sample.")
            }
        }
        .navigationTitle("Apple Health")
        .onAppear { refresh() }
        .onChange(of: worker?.progressRevision) { refresh() }
        .onChange(of: phase) { _, value in
            if value == .active { refresh() }
        }
    }

    // MARK: - Permissions and Progress

    private var permissions: some View {
        Section("Write permissions") {
            ForEach(HealthWriteType.allCases, id: \.self) { type in
                VStack(alignment: .leading) {
                    Text(type.displayName).font(.headline)
                    Text(HealthAuthorizationController.statusLabel(for: authorization.statuses[type]))
                    if let status = statuses[type], status.hasWork {
                        Text(status.message(enabled: enabled)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            #if targetEnvironment(simulator)
            Text("Simulator drinks stay separate from Apple Health.")
            #else
            if authorization.statuses.values.contains(.notDetermined) {
                Button("Review permissions") {
                    Task {
                        await authorization.requestAuthorizationFromUserAction()
                        worker?.wake()
                    }
                }
                .disabled(authorization.isRequesting)
            }
            if authorization.statuses.values.contains(.denied) {
                Text("In Health on iPhone, open your profile, then Apps and Services and Watered. Allow the types you want to share.")
            }
            if authorization.requestError != nil {
                Text("Watered couldn’t request access. Try again.")
            }
            Button("Refresh permissions") {
                authorization.refreshAuthorization()
                worker?.wake()
            }
            #endif
        }
    }

    // MARK: - Local Recovery

    private func issue(_ item: HealthIssueRecords.Item) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            let type = HealthWriteType(rawValue: item.typeID)?.displayName ?? "Estimate"
            if let sample = item.sample {
                Text("\(type) · \(sample.quantity.formatted()) \(sample.unit.label)").font(.headline)
                Text(sample.loggedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text(item.drinkName ?? type).font(.headline)
                if let date = item.noticeLoggedAt {
                    Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption2)
                }
            }
            Text(item.message).font(.footnote)
            if item.canRetry {
                Button("Try again") {
                    do { try worker?.retryIssues([item.identity]) }
                    catch { self.error = "Couldn’t retry this sample." }
                }
                .disabled(worker?.isProcessing == true)
            }
            if item.canDismiss {
                Button("Dismiss") {
                    do { try session.dismiss(item, from: issues) }
                    catch { self.error = "Couldn’t dismiss this issue." }
                }
            }
        }
        .buttonStyle(.bordered)
    }

    private func setEnabled(_ value: Bool) {
        guard let worker else { return }
        do {
            try worker.setEnabled(value)
            refresh()
        } catch {
            self.error = "Couldn’t save your sync preference."
        }
    }

    private func refresh() {
        guard let worker else { return }
        do {
            let snapshot = try worker.exportStatus()
            try session.refreshIssues(issues)
            enabled = snapshot.enabled
            statuses = snapshot.statuses
            authorization.refreshAuthorization()
            loaded = true
            error = nil
        } catch {
            loaded = false
            self.error = "Couldn’t read sync status."
        }
    }
}
