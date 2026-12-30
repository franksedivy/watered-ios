#if DEBUG
import Foundation

/// One synchronous submission on the main actor. Feedback marks the UI request,
/// not a rendered frame or the physical delivery of a Watch haptic.
@MainActor
enum DebugDrinkTiming {
    private static var start: ContinuousClock.Instant?
    private static var commit: ContinuousClock.Instant?

    static func begin() {
        start = .now
        commit = nil
    }

    static func committed() {
        if start != nil { commit = .now }
    }

    static func end() {
        defer { start = nil; commit = nil }
        guard let start, let commit else { return }
        let feedback = ContinuousClock.now
        let local = start.duration(to: commit)
        let response = commit.duration(to: feedback)
        wateredLog("Drink timing | tap to commit \(local) | commit to feedback request \(response)")
    }
}
#endif
