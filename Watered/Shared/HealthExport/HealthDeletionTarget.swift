import Foundation

/// Verify cleanup against frozen facts, never a current catalogue recipe.
nonisolated struct HealthDeletionTarget: Equatable, Sendable {
    let entryID: UUID
    let type: HealthWriteType
    let syncIdentifier: String

    var sample: HealthSampleSpecification? = nil

    var isValid: Bool {
        if let sample, sample.entryID != entryID || sample.type != type || sample.syncIdentifier != syncIdentifier { return false }
        return syncIdentifier == HealthSampleSpecification.syncIdentifier(entryID: entryID, type: type)
    }
}
