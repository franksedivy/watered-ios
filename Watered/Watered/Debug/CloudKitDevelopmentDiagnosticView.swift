#if DEBUG
import SwiftData
import SwiftUI

/// Explicit entry point for development cloud validation, separate from app history and Health.
struct CloudKitDevelopmentDiagnosticView: View {
    @State private var container: ModelContainer?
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
                    .disabled(container != nil || initialization.isInitializing || initialization.requiresRestart)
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
            } footer: {
                Text("Two independent fixed test drinks. A matching record can remain from an earlier run.")
            }
        }
        .navigationTitle("CloudKit check")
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
