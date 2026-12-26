#if DEBUG
import CloudKit
import CoreData
import Testing
@testable import Watered

struct CloudKitEventDiagnosticsTests {
    typealias Phase = CloudKitEventDiagnostics.Phase

    @Test func classifiesOnlyKnownCloudKitFailures() {
        #expect(Phase(ended: false, succeeded: false, error: nil) == .started)
        #expect(Phase(ended: true, succeeded: true, error: nil) == .succeeded)
        #expect(Phase(ended: true, succeeded: false, error: nil) == .failed(nil))
        for (code, category): (CKError.Code, CloudKitEventDiagnostics.Failure) in [
            (.networkUnavailable, .network), (.networkFailure, .network),
            (.notAuthenticated, .account), (.accountTemporarilyUnavailable, .account),
            (.requestRateLimited, .throttled), (.internalError, .other)
        ] {
            let error = NSError(domain: CKErrorDomain, code: code.rawValue)
            #expect(Phase(ended: true, succeeded: false, error: error) == .failed(category))
        }
    }

    @Test func overlappingActivityAndRepeatedObservation() {
        var trace = CloudKitEventDiagnostics()
        let first = UUID(), second = UUID()
        #expect(trace.message(id: first, type: .import, phase: .started) != nil)
        #expect(trace.message(id: second, type: .import, phase: .started) != nil)
        #expect(trace.message(id: first, type: .import, phase: .started) == nil)
        #expect(trace.message(id: second, type: .import, phase: .failed(nil)) != nil)
        #expect(trace.message(id: first, type: .import, phase: .succeeded) != nil)
        #expect(trace.message(id: second, type: .import, phase: .failed(nil)) == nil)
        #expect(trace.message(id: first, type: .import, phase: .started) == nil)
    }

    @Test func terminalWithoutStartExcludesIdentifiersAndErrorDetails() throws {
        var trace = CloudKitEventDiagnostics()
        let error = NSError(domain: "synthetic", code: CKError.Code.networkFailure.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "private details"])
        let phase = Phase(ended: true, succeeded: false, error: error)
        #expect(phase == .failed(.other))
        for type in [NSPersistentCloudKitContainer.EventType.setup, .import, .export] {
            let id = UUID()
            let result = trace.message(id: id, type: type, phase: phase)
            let message = try #require(result)
            #expect(!message.contains(id.uuidString))
            #expect(!message.contains("private details"))
            #expect(!message.contains("synthetic"))
            #expect(trace.message(id: id, type: type, phase: phase) == nil)
        }
    }
}
#endif
