#if DEBUG
import SwiftUI
import SwiftData

/// User-driven recovery of acknowledged local exports. Opening this screen performs no Health I/O.
struct DebugHealthRecoveryView: View {
    let coordinator: HealthExportCoordinator
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStores.self) private var appStores: AppStores?
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: HealthRecoverySession?
    @State private var firstDay = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    @State private var lastDay = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    @State private var calendar = Calendar.current
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                Text("Restore missing samples from previously successful Watered exports. This can recreate samples you deliberately deleted in Health.")
                Text("Health iCloud sync can carry these changes to your other devices. Let syncing finish before recovery. Checks cover Watered’s current Health source on this device, not other sources.")
                    .font(.footnote)
            }
            Section("Dates of logged drinks") {
                DatePicker("From", selection: $firstDay, displayedComponents: .date)
                DatePicker("Through", selection: $lastDay, displayedComponents: .date)
                Text("Dates use \(calendar.timeZone.identifier). Both selected days are included.").font(.footnote)
                Button("Preview recovery") {
                    guard let interval else { return }
                    Task { await session?.preview(interval: interval) }
                }
                .disabled(interval == nil || session == nil)
                .accessibilityIdentifier("healthRecoveryPreview")
            }
            .disabled(session?.isBusy == true)

            if let plan = session?.plan {
                Section("Preview") {
                    LabeledContent("Eligible exports", value: plan.selection.specifications.count.formatted())
                    ForEach(HealthWriteType.allCases, id: \.self) { type in
                        LabeledContent(type.displayName, value: (plan.selection.counts[type] ?? 0).formatted())
                    }
                    LabeledContent("Missing in Health", value: plan.missing.formatted())
                    LabeledContent("Already matching", value: plan.existing.formatted())
                    ForEach(HealthRecoverySelection.Exclusion.allCases, id: \.self) { reason in
                        if let count = plan.selection.excluded[reason], count > 0 {
                            LabeledContent(reason.rawValue, value: count.formatted())
                        }
                    }
                    Button("Recover missing samples") { confirming = true }
                        .disabled(plan.missing == 0 || session?.isBusy == true)
                        .accessibilityIdentifier("healthRecoveryConfirm")
                }
            }
            if session?.isBusy == true {
                Section {
                    ProgressView(session?.phase ?? "Working…")
                    Button("Stop after current operation") { session?.cancel() }
                }
            }
            if let error = session?.error {
                Section("Recovery stopped") { Text(error.message) }
            }
            if let result = session?.result {
                Section(result.completed ? "Recovery verified" : "Partial result") {
                    LabeledContent("Saved", value: result.saved.formatted())
                    LabeledContent("Skipped existing", value: result.skipped.formatted())
                    LabeledContent("Verified", value: result.verified.formatted())
                    LabeledContent("Failures", value: result.failed.formatted())
                    Text("Verification is local to this device; it does not confirm iCloud delivery. Results last until the next preview or leaving this screen. After an interruption, preview again: matching samples are skipped.")
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Health recovery")
        .confirmationDialog("Recover historical Health samples?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Recover selected samples") { Task { await session?.recover() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let plan = session?.plan {
                Text("Check \(plan.selection.specifications.count) exports from \(firstDay.formatted(date: .abbreviated, time: .omitted)) through \(lastDay.formatted(date: .abbreviated, time: .omitted)) (\(calendar.timeZone.identifier)); \(plan.missing) are currently missing. Existing matching samples are skipped. This writes to Health and may sync to your other devices.")
            }
        }
        .onAppear {
            guard session == nil else { return }
            let container = modelContext.container
            session = HealthRecoverySession(
                client: AppleHealthRecoveryClient(enabled: coordinator.client is AppleHealthKitClient),
                selection: { try HealthRecoverySelectionReader.read(in: container, interval: $0, history: appStores?.history,
                                                                  owner: coordinator.client.queueOwner) },
                acquire: { coordinator.beginRecovery() }, release: { coordinator.endRecovery() })
        }
        .onChange(of: firstDay) { session?.invalidate() }
        .onChange(of: lastDay) { session?.invalidate() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session?.cancel() }
        }
        .onDisappear { session?.cancel() }
        .interactiveDismissDisabled(session?.isBusy == true)
    }

    private var interval: DateInterval? {
        let start = calendar.startOfDay(for: firstDay)
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastDay)), start < end else { return nil }
        return DateInterval(start: start, end: end)
    }
}
#endif
