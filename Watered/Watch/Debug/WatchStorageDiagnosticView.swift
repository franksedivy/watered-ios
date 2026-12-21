#if DEBUG
import SwiftUI

/// Manual device checks against a dedicated synthetic database, never Today data.
struct WatchStorageDiagnosticView: View {
    @State private var count: Int?
    @State private var message = "Checking synthetic storage…"
    @State private var confirmReset = false

    var body: some View {
        List {
            Text("Debug only. Separate synthetic store. No cloud or Health export.").font(.footnote)
            Text(message)
            if let count { Text("Verified rows: \(count)") }
            Button("Save baseline") { perform("Baseline verified. Quit and relaunch, then open this screen again.") { try $0.saveBaseline() } }
                .disabled(count != 0)
            Button("Simulate failed save") { perform("Rollback verified. Still one row. You can relaunch before retrying.") { try $0.simulateFailure() } }
                .disabled(count != 1)
            Button("Retry save") { perform("Two rows verified. Quit and relaunch to check they survive.") { try $0.retrySave() } }
                .disabled(count != 1)
            Button("Verify stored rows") { perform("Stored identities and captured facts verified.") { _ in } }
            Button("Reset synthetic data", role: .destructive) { confirmReset = true }
        }
        .navigationTitle("Storage check")
        .onAppear { perform("Stored identities and captured facts verified.") { _ in } }
        .confirmationDialog("Clear only diagnostic data?", isPresented: $confirmReset) {
            Button("Reset synthetic data", role: .destructive) {
                perform("Synthetic store cleared.") { try $0.reset() }
            }
        }
    }

    /// Executes a diagnostic and rereads committed state; errors never display a success count.
    /// - Parameters:
    ///   - success: Result text displayed only after verification succeeds.
    ///   - action: Synthetic operation; thrown errors become a fixed, non-personal message.
    private func perform(_ success: String, action: (WatchStorageDiagnostic) throws -> Void) {
        do {
            let diagnostic = try WatchStorageDiagnostic()
            try action(diagnostic)
            count = try diagnostic.verify()
            message = success
        } catch {
            count = nil
            message = "Check failed. Retry verification; no automatic reset was performed."
            wateredLog("Watch synthetic storage diagnostic failed.")
        }
    }
}
#endif
