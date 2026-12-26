#if DEBUG
import Testing
@testable import Watered

@MainActor
struct WatchPairingDiagnosticsTests {
    @Test func reportsInitialConfirmationTransitionsAndRecoveryOnlyOnce() {
        var diagnostics = WatchPairingDiagnostics()
        var messages: [String] = []
        let states: [WatchPairingDiagnostics.Status] = [
            .unsupported, .activationFailed, .unpaired, .paired, .activationFailed, .paired, .unpaired
        ]
        for state in states {
            diagnostics.report(state) { messages.append($0) }
            diagnostics.report(state) { messages.append($0) }
        }
        #expect(messages.count == states.count)
        #expect(Set(messages).count == 4)
    }
}
#endif
