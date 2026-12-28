import SwiftUI
import SwiftData

/// Narrow deletion feedback; the broader export controls remain separate.
struct HealthCleanupSection: View {
    let coordinator: HealthExportCoordinator
    @Query(filter: #Predicate<PersistentHealthExport> { $0.operation == "delete" })
    private var records: [PersistentHealthExport]
    @State private var reviewFailed = false

    var body: some View {
        let active = records.filter { !$0.cleanupFinished && $0.cleanupOutcome != .unconfirmed }
        let unresolved = records.filter { $0.cleanupOutcome == .unconfirmed }
        if !active.isEmpty {
            Section("Apple Health cleanup") {
                if active.contains(where: { $0.status == "authorizationBlocked" }) {
                    Text("Deleted from Watered. To remove its Apple Health data, restore permission or delete it in Health.")
                } else if active.contains(where: { $0.status == "invalid" }) {
                    Text("Deleted from Watered. Automatic Apple Health cleanup could not be completed. You can delete the remaining Watered samples in Health.")
                } else {
                    Text("Deleted from Watered. Apple Health cleanup is pending. Keep Watered open to finish.")
                }
                if coordinator.persistenceFailed {
                    Text("Cleanup progress could not be saved. It will retry when storage is available.")
                }
                Button("Retry now") { coordinator.retryNow() }
                    .accessibilityIdentifier("healthCleanupRetry")
            }
        }
        ForEach(unresolved, id: \.identity) { record in
            Section("Check Apple Health") {
                Text("Deleted from Watered. We couldn’t confirm removal from Apple Health.")
                Text(HealthWriteType(rawValue: record.typeID)?.displayName ?? "Watered sample")
                if let sample = record.cleanupSample {
                    Text("\(sample.quantity.formatted()) \(sample.unit.label) · \(sample.loggedAt.formatted())")
                }
                Button("Try again") { review(record.identity, .retry) }
                Button("I've checked Apple Health") { review(record.identity, .checkedInHealth) }
            }
        }
        if reviewFailed {
            Text("Couldn’t save your choice. Please try again.")
        }
    }

    private func review(_ identity: String, _ decision: HealthExportCoordinator.CleanupDecision) {
        do {
            try coordinator.reviewCleanup(identity: identity, decision: decision)
            reviewFailed = false
        } catch {
            reviewFailed = true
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
