import SwiftUI
import SwiftData

/// A drink can have several independent Health jobs. Deleted drinks may have only frozen samples left.
struct HealthSyncIssuesView: View {
    let coordinator: HealthExportCoordinator
    let authorization: HealthAuthorizationController
    let analytics: any AnalyticsClient
    let entries: [DrinkEntry]
    let displayUnit: LiquidUnit
    let issues: HealthIssueRecords
    let container: ModelContainer
    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshFailed = false
    @State private var reviewFailed = false

    var body: some View {
        let records = issues.records
        let groups = Dictionary(grouping: records, by: \.entryID)
        let visible = entries.filter { groups[$0.id] != nil }
        let visibleIDs = Set(visible.map(\.id))
        let missing = groups.keys.filter { !visibleIDs.contains($0) }.sorted { $0.uuidString < $1.uuidString }
        List {
            if !records.isEmpty {
                Section {
                    ForEach(visible) { entry in
                        issueRow(groups[entry.id] ?? [], entry: entry)
                    }
                    ForEach(missing, id: \.self) { id in
                        issueRow(groups[id] ?? [], entry: nil)
                    }
                } header: {
                    Text("Some drinks couldn’t be synced with Apple Health. Your drink history in Watered is unaffected.")
                        .textCase(nil)
                }
            }
            if authorization.requestError != nil {
                Text("Watered couldn’t complete the permission request. Try again.")
            }
            if refreshFailed {
                Button("Reload syncing issues") { refresh(markSeen: true) }
            }
            if coordinator.persistenceFailed || reviewFailed {
                Text("Couldn’t save progress. Please try again.")
            }
        }
        .overlay {
            if records.isEmpty && !refreshFailed {
                ContentUnavailableView("No syncing issues", systemImage: "heart")
            }
        }
        .onAppear { refresh(markSeen: true) }
        .onChange(of: coordinator.progressRevision) { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
        .navigationTitle("Syncing issues")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func refresh(markSeen: Bool = false) {
        do {
            try issues.refresh(in: ModelContext(container), markSeen: markSeen)
            refreshFailed = false
        } catch {
            refreshFailed = true
        }
    }

    private func issueRow(_ jobs: [HealthIssueRecords.Item], entry: DrinkEntry?) -> some View {
        let date = entry?.loggedAt ?? jobs.compactMap { $0.sample?.loggedAt }.first
        let name = entry?.displayName ?? jobs.compactMap(\.drinkName).first
        let volume = entry?.amount.volume ?? jobs.compactMap(\.volumeML).first.map {
            Measurement(value: $0, unit: UnitVolume.milliliters)
        }
        let retryIDs = Set(jobs.filter(\.canRetry).map(\.identity))
        let permissions = Set(jobs.filter(\.needsPermission).compactMap { HealthWriteType(rawValue: $0.typeID) })
        let canDismiss = jobs.allSatisfy(\.canDismiss)
        let headline: String
        if let name, let volume {
            headline = "\(name) · \(VolumeFormatter().string(from: volume, displayedAs: displayUnit))"
        } else {
            headline = jobs.map { job in
                let type = HealthWriteType(rawValue: job.typeID)?.displayName ?? "Estimate"
                guard let sample = job.sample else { return type }
                return "\(type) · \(sample.quantity.formatted()) \(sample.unit.label)"
            }.joined(separator: ", ")
        }
        let messages = jobs.map(\.message).reduce(into: [String]()) { result, message in
            if !result.contains(message) { result.append(message) }
        }
        return HealthIssueRow(headline: headline, timestamp: date?.formatted(),
                              onDismiss: canDismiss ? { dismiss(jobs) } : nil) {
            Text(messages.joined(separator: " ")).font(.subheadline).foregroundStyle(.secondary)
        } actions: {
            if !permissions.isEmpty {
                HealthPermissionReviewButton(authorization: authorization, analytics: analytics,
                                             types: permissions, retryIfGranted: true,
                                             afterReview: { coordinator.wake() })
            }
            if !retryIDs.isEmpty {
                Button("Try again") { retry(retryIDs) }
                    .disabled(coordinator.isProcessing)
                    .accessibilityIdentifier("healthCleanupRetry")
            }
        }
    }

    private func dismiss(_ jobs: [HealthIssueRecords.Item]) {
        do {
            try issues.dismiss(jobs, in: container)
            reviewFailed = false
        } catch {
            reviewFailed = true
        }
    }

    private func retry(_ identities: Set<String>) {
        do {
            try coordinator.retryIssues(identities)
            reviewFailed = false
            refresh()
        } catch {
            reviewFailed = true
        }
    }
}

private struct HealthIssueRow<Details: View, Actions: View>: View {
    let headline: String
    let timestamp: String?
    let onDismiss: (() -> Void)?
    @ViewBuilder let details: () -> Details
    @ViewBuilder let actions: () -> Actions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @State private var leaving = false
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headline).font(.headline)
            if let timestamp {
                Text(timestamp).font(.caption).foregroundStyle(.secondary)
            }
            details()
            ViewThatFits(in: .horizontal) {
                HStack { buttons }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { buttons }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .offset(x: leaving && !reduceMotion ? width * (direction == .leftToRight ? -1 : 1) : 0)
        .opacity(leaving ? 0 : 1)
        .disabled(leaving)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("healthIssueDrink")
    }

    @ViewBuilder private var buttons: some View {
        actions()
        if let onDismiss {
            Button("Dismiss") {
                withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.26)) {
                    leaving = true
                } completion: {
                    withAnimation(.easeOut(duration: 0.18)) {
                        onDismiss()
                        leaving = false
                    }
                }
            }
            .accessibilityIdentifier("healthIssueDismiss")
        }
    }
}

private extension HealthSampleSpecification.Unit {
    var label: String {
        switch self {
        case .milliliters: "ml"
        case .milligrams: "mg"
        case .count: "drinks"
        }
    }
}
