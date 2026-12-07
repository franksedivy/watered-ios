#if DEBUG
import SwiftData
import SwiftUI

/// Explicit entry point for development cloud validation, separate from app history and Health.
struct CloudKitDevelopmentDiagnosticView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var healthWriter: ModelContainer?
    #if os(iOS)
    @State private var healthReceiver: CloudKitHealthDiagnostic?
    #endif
    @State private var container: ModelContainer?
    @State private var restorationContainer: ModelContainer?
    @State private var message = "Store not opened."
    @State private var initialization = CloudKitDevelopmentDiagnostic.initialization

    var body: some View {
        List {
            Section {
                Text(message)
                Button(action: initializeSchema) {
                    HStack {
                        Text("Initialize development schema")
                        Spacer()
                        if initialization.isInitializing {
                            ProgressView()
                                .accessibilityLabel("Initializing development schema")
                        }
                    }
                }
                    .disabled(initialization.isInitializing || initialization.requiresRestart
                        || container != nil || initialization.storeOpeningAttempted)
            } header: {
                Text("Development only. Opens a separate synthetic store with CloudKit. No personal history or Health export.")
                    .textCase(nil)
            } footer: {
                Text("Initialize before opening. Restart the app to initialize after any store-opening attempt.")
            }

            Section {
                Button("Open synthetic store") { openStore() }
                    .disabled(container != nil || restorationContainer != nil || initialization.isInitializing || initialization.requiresRestart)
                #if os(watchOS)
                Button("Save synthetic drink") { saveSyntheticDrink(.first) }
                    .disabled(container == nil || initialization.isInitializing)
                Button("Save offline fixture") { saveSyntheticDrink(.offline) }
                    .disabled(container == nil || initialization.isInitializing)
                #elseif os(iOS)
                Button("Verify received drink") { verifyReceivedDrink(.first) }
                    .disabled(container == nil || initialization.isInitializing)
                Button("Verify offline fixture") { verifyReceivedDrink(.offline) }
                    .disabled(container == nil || initialization.isInitializing)
                #endif
                Button("Verify all three fixtures") {
                    guard let container else { return }
                    do {
                        message = try CloudKitDevelopmentDiagnostic.verifyRestoration(in: container)
                            ? "All three fixtures match exactly once."
                            : "Not all three fixtures are present yet."
                    } catch { message = "Fixture verification failed. No data was changed." }
                }
                .disabled(container == nil || initialization.isInitializing)
            } footer: {
                Text("Two original fixed test drinks, plus the iPhone restoration fixture when created. A matching record can remain from an earlier run.")
            }
            #if os(iOS)
            Section {
                Button("Start fresh restoration and save local drink") { openRestoration(create: true) }
                    .disabled(restorationContainer != nil || container != nil || initialization.isInitializing || initialization.requiresRestart)
                Button("Resume restoration store") { openRestoration(create: false) }
                    .disabled(restorationContainer != nil || container != nil || initialization.isInitializing || initialization.requiresRestart)
                Button("Retry restoration local save") { saveRestorationLocal() }
                    .disabled(restorationContainer == nil)
                Button("Verify restored and local drinks") {
                    guard let restorationContainer else { return }
                    do {
                        message = try CloudKitDevelopmentDiagnostic.verifyRestoration(in: restorationContainer)
                            ? "All three fixtures match exactly once. Relaunch and verify again."
                            : "Restoration incomplete. Keep this screen open and verify again later."
                    } catch { message = "Restoration verification failed. No data was changed." }
                }
                .disabled(restorationContainer == nil)
            } footer: {
                Text("Separate receiving store. Start once on one iPhone; resume after relaunch. Existing fixtures and stores are preserved. Prior cloud copies can affect repeat tests.")
            }
            #endif

            Section {
                #if os(iOS)
                Button("Create fourth fixture — setup only") { conflictAction(.create) }
                Button("Delete fourth fixture", role: .destructive) { conflictAction(.delete) }
                #elseif os(watchOS)
                Button("Save stale fourth-fixture update") { conflictAction(.update) }
                #endif
                Button("Check fourth fixture locally") {
                    wateredLog("CloudKit fourth-fixture local check button tapped.")
                    conflictAction(.check)
                }
            } header: {
                Text("Deletion conflict test")
            } footer: {
                Text("Only the fourth fixture is changed. Create once on iPhone, confirm original on both, then follow the offline test sequence. Never recreate after deletion. Absence alone does not prove cloud deletion.")
            }
            .disabled((container ?? restorationContainer) == nil || initialization.isInitializing)

            Section {
                #if os(iOS)
                Button("Create fifth fixture — setup only") { conflictAction(.create, scenario: .updateFirst) }
                Button("Delete fifth fixture", role: .destructive) { conflictAction(.delete, scenario: .updateFirst) }
                #elseif os(watchOS)
                Button("Save fifth-fixture update") { conflictAction(.update, scenario: .updateFirst) }
                #endif
                Button("Check fifth fixture locally") {
                    wateredLog("CloudKit fifth-fixture local check button tapped.")
                    conflictAction(.check, scenario: .updateFirst)
                }
            } header: {
                Text("Reverse arrival test")
            } footer: {
                Text("Fifth fixture only. Queue deletion on offline iPhone, confirm Watch update in cloud first, then reconnect iPhone. Never recreate after deletion.")
            }
            .disabled((container ?? restorationContainer) == nil || initialization.isInitializing)

            Section {
                #if os(watchOS)
                Button("Open marker writer") {
                    do { healthWriter = try CloudKitHealthFixtures.open(); message = "Marker writer opened. No delivery verified." }
                    catch { message = "Marker writer could not open. No reset performed." }
                }
                .disabled(healthWriter != nil)
                Button("Create sixth fixture") { healthWriterAction(.deletion, delete: false) }
                    .disabled(healthWriter == nil)
                Button("Mark sixth fixture deleted", role: .destructive) { healthWriterAction(.deletion, delete: true) }
                    .disabled(healthWriter == nil)
                Button("Create seventh arrival fixture") { healthWriterAction(.arrival, delete: false) }
                    .disabled(healthWriter == nil)
                #elseif os(iOS)
                if let healthReceiver { Text(healthReceiver.message) }
                Button("Open fake Health receiver") {
                    do {
                        healthReceiver = try CloudKitHealthDiagnostic.open()
                        healthReceiver?.startObserving()
                        Task { await healthReceiver?.reconcile() }
                    } catch { message = "Fake receiver could not open. No reset performed." }
                }
                .disabled(healthReceiver != nil)
                Button("Seed sixth prior acknowledgement") { seedHealth(.deletion) }
                    .disabled(healthReceiver == nil || healthReceiver?.isProcessing == true)
                Button("Seed seventh waiting local job") { seedHealth(.arrival) }
                    .disabled(healthReceiver == nil || healthReceiver?.isProcessing == true)
                Button("Inspect fake Health state") {
                    do { try healthReceiver?.refresh() }
                    catch { message = "Fake Health inspection failed." }
                }
                .disabled(healthReceiver == nil)
                Button("Reconcile fake Health now") { Task { await healthReceiver?.reconcile() } }
                    .disabled(healthReceiver == nil || healthReceiver?.isProcessing == true)
                #endif
            } header: {
                Text("Durable deletion and arrival")
            } footer: {
                Text("Sixth and seventh fixtures only. Watch writes history; iPhone uses a local fake Health client. Seed the sixth before deletion and the seventh before arrival. No Apple Health access. Existing fixtures are preserved.")
            }
            .disabled(initialization.isInitializing || initialization.requiresRestart)

            Section {
                #if os(iOS)
                Button("Create eighth fixture — setup only") { retainedMarkerAction(.create) }
                Button("Mark eighth fixture deleted", role: .destructive) { retainedMarkerAction(.mark) }
                #elseif os(watchOS)
                Button("Save stale eighth-fixture edit") { retainedMarkerAction(.edit) }
                #endif
                Button("Check eighth fixture locally") { retainedMarkerAction(nil) }
            } header: {
                Text("Retained marker versus stale edit")
            } footer: {
                Text("Eighth fixture only. Use Open marker writer on Watch and Open fake Health receiver on iPhone. No Health job is seeded for this fixture. Confirm original on both before disconnecting Watch. Never recreate after deletion.")
            }
            .disabled(retainedMarkerStore == nil || initialization.isInitializing || initialization.requiresRestart)

            Section {
                Button("Check ninth fixture locally") { retainedMarkerAction(nil, scenario: .editFirst) }
            } header: {
                Text("Ninth fixture — preserved investigation")
            } footer: {
                Text("Unexpected edited state; cause unresolved. Read-only here. Use the fresh tenth fixture to restart.")
            }
            .disabled(retainedMarkerStore == nil || initialization.isInitializing || initialization.requiresRestart)

            Section {
                #if os(iOS)
                Button("Create tenth fixture — setup only") { retainedMarkerAction(.create, scenario: .editFirstRestart) }
                Button("Mark tenth fixture deleted", role: .destructive) { retainedMarkerAction(.mark, scenario: .editFirstRestart) }
                #elseif os(watchOS)
                Button("Save tenth-fixture edit") { retainedMarkerAction(.edit, scenario: .editFirstRestart) }
                #endif
                Button("Check tenth fixture locally") { retainedMarkerAction(nil, scenario: .editFirstRestart) }
            } header: {
                Text("Retained marker — fresh reverse arrival")
            } footer: {
                Text("Tenth fixture only. Queue the marker on offline iPhone, confirm Watch edit in cloud first, then reconnect iPhone. Never recreate after deletion. No Health job is seeded.")
            }
            .disabled(retainedMarkerStore == nil || initialization.isInitializing || initialization.requiresRestart)

        }
        .navigationTitle("CloudKit check")
        .onChange(of: scenePhase) { _, phase in
            #if os(iOS)
            if phase == .active { Task { await healthReceiver?.reconcile() } }
            #endif
        }
    }

    private var retainedMarkerStore: ModelContainer? {
        #if os(iOS)
        healthReceiver?.history
        #else
        healthWriter
        #endif
    }

    private func retainedMarkerAction(_ action: CloudKitRetainedMarkerDiagnostic.Action?,
                                      scenario: CloudKitRetainedMarkerDiagnostic.Scenario = .markerFirst) {
        guard let store = retainedMarkerStore else { return }
        do {
            if let action { try CloudKitRetainedMarkerDiagnostic.perform(action, in: store, scenario: scenario) }
            message = try CloudKitRetainedMarkerDiagnostic.state(in: store, scenario: scenario).message
            wateredLog("CloudKit retained-marker local state checked; cloud convergence unverified.")
        } catch { message = "Eighth-fixture action refused or failed: missing, marked, duplicate or unexpected data. No success confirmed." }
        if scenario != .markerFirst {
            let ordinal = scenario == .editFirst ? "Ninth" : "Tenth"
            message = message.replacingOccurrences(of: "Eighth", with: ordinal)
                .replacingOccurrences(of: "eighth", with: ordinal.lowercased())
        }
    }

    private func healthWriterAction(_ kind: CloudKitHealthFixtures.Kind, delete: Bool) {
        guard let healthWriter else { return }
        do {
            if delete { try CloudKitHealthFixtures.markDeleted(in: healthWriter) }
            else { try CloudKitHealthFixtures.create(kind, in: healthWriter) }
            message = delete ? "Sixth marker saved locally; cloud delivery unverified."
                : "Synthetic Health fixture saved locally; cloud delivery unverified."
        } catch { message = "Marker action failed or fixture was unexpected. No success confirmed." }
    }

    #if os(iOS)
    private func seedHealth(_ kind: CloudKitHealthFixtures.Kind) {
        do {
            try healthReceiver?.seed(kind)
            Task { await healthReceiver?.reconcile() }
        } catch { message = "Seeding refused: wrong arrival state, existing work, completed receipt or persistence failure." }
    }
    #endif

    private enum ConflictAction { case create, delete, update, check }

    private func conflictAction(_ action: ConflictAction, scenario: CloudKitDevelopmentDiagnostic.ConflictScenario = .deletionFirst) {
        guard let store = container ?? restorationContainer else { return }
        do {
            switch action {
            case .create:
                let saved = try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: store, fixture: scenario.fixture)
                message = saved ? "Fourth fixture saved locally. Confirm original on both devices before disconnecting."
                    : "Original fourth fixture already present. No new record created."
            case .delete:
                let deleted = try CloudKitDevelopmentDiagnostic.deleteConflictFixture(in: store, scenario: scenario)
                message = deleted ? "Fourth fixture deleted locally. Cloud deletion unverified."
                    : "Fourth fixture absent locally. This does not prove cloud deletion."
            case .update:
                let saved = try CloudKitDevelopmentDiagnostic.updateStaleConflictFixture(in: store, scenario: scenario)
                message = saved ? "Stale fourth-fixture update saved locally. Conflict outcome unverified."
                    : "Stale fourth-fixture update already stored."
            case .check:
                switch try CloudKitDevelopmentDiagnostic.conflictState(in: store, scenario: scenario) {
                case .absent: message = "Fourth fixture absent locally. Compare cloud and both devices; no global success confirmed."
                case .original: message = "Original fourth fixture matches exactly once."
                case .updated: message = "Updated fourth fixture matches exactly once. If deletion was confirmed, record this as a possible resurrection."
                }
            }
        } catch { message = "Fourth-fixture action failed: missing, unexpected, duplicate or unreadable data, or save failure. No success confirmed." }
        if scenario == .updateFirst {
            message = message.replacingOccurrences(of: "Fourth", with: "Fifth")
                .replacingOccurrences(of: "fourth", with: "fifth")
                .replacingOccurrences(of: "Stale fifth-fixture", with: "Fifth-fixture")
        }
    }

    #if os(watchOS)
    private func saveSyntheticDrink(_ fixture: CloudKitDevelopmentDiagnostic.Fixture) {
        guard let container else { return }
        do {
            let saved = try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container, fixture: fixture)
            message = saved
                ? "Synthetic drink saved locally. Upload is not yet verified."
                : "Matching synthetic drink already stored. No new drink created; upload unverified."
            message = "\(fixture.label): " + message
        } catch {
            message = "\(fixture.label): Save or verification failed. No success confirmed; existing data was not reset."
        }
    }
    #elseif os(iOS)
    private func verifyReceivedDrink(_ fixture: CloudKitDevelopmentDiagnostic.Fixture) {
        guard let container else { return }
        do {
            message = try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container, fixture: fixture)
                ? "Received fixture matches: UUID, amount, timestamps and captured estimates. It may be from an earlier run."
                : "Not received in this local store yet. Keep this screen open and verify again later."
            message = "\(fixture.label): " + message
        } catch {
            message = "\(fixture.label): Verification failed: unable to read one exact matching fixture. No data was changed."
        }
    }
    #endif

    #if os(iOS)
    private func openRestoration(create: Bool) {
        do {
            restorationContainer = try CloudKitDevelopmentDiagnostic.openRestorationStore(create: create)
            if create { saveRestorationLocal() }
            else { message = "Restoration store resumed. Verify restored and local drinks." }
        } catch {
            message = "Receiver could not open. Start requires a new receiver; resume requires an existing one. No data was reset."
        }
    }

    private func saveRestorationLocal() {
        guard let restorationContainer else { return }
        do {
            let pending = try CloudKitDevelopmentDiagnostic.saveRestorationLocalDrink(in: restorationContainer)
            message = pending
                ? "Local drink saved. Both restored fixtures were absent at the pre-save check. Cloud convergence unverified."
                : "Local fixture matches, but this attempt does not prove saving before restoration."
        } catch { message = "Local save failed. Retry is available; no success confirmed." }
    }
    #endif

    /// Runs the explicit server-schema operation before any SwiftData opening in this process.
    private func initializeSchema() {
        Task { @MainActor in
            message = "Initializing development schema…"
            do {
                try await CloudKitDevelopmentDiagnostic.initializeDevelopmentSchema()
                message = "Initialization returned successfully. Verify Record Types in the Development console."
            } catch {
                message = "Initialization failed. Restart before retrying. No data was reset."
            }
        }
    }

    /// Retains the opened container without inserting records or reporting cloud success.
    private func openStore() {
        do {
            container = try CloudKitDevelopmentDiagnostic.openStore()
            message = "Local store opened. Cloud setup and delivery are not yet verified."
        } catch {
            message = "Opening failed. You can retry; no data was reset."
        }
    }
}
#endif
