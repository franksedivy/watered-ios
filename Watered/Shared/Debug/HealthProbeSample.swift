#if DEBUG
import Foundation
import HealthKit

/// One explicitly requested synthetic sample. Never insert it into drink history or the export queue.
nonisolated struct HealthProbeSample: Codable, Identifiable {
    let id: UUID
    let type: HealthWriteType
    let date: Date
    var acknowledged = false
    var deletionCount: Int?
    /// Older records decode with nil and retain their original verification and cleanup identities.
    let session: Int?
    static let currentSession = 2

    init(type: HealthWriteType, date: Date = .now) {
        id = UUID()
        session = Self.currentSession
        self.type = type
        self.date = date
    }

    var target: HealthDeletionTarget {
        HealthDeletionTarget(entryID: id, type: type,
            syncIdentifier: HealthSampleSpecification.syncIdentifier(entryID: id, type: type))
    }

    /// Use fixed synthetic facts so the expected value is independent of changes to the catalogue.
    func specification() throws -> HealthSampleSpecification {
        let facts = DrinkCatalogueSnapshot(
            drinkID: "debug-probe", drinkName: "Health test", caffeineVariant: .regular,
            shotCount: nil, hydrationContribution: nil, caffeineAmount: 37,
            catalogueVersion: "debug", calculationVersion: "debug", catalogueSchemaVersion: nil,
            waterAmount: 213, isNonAlcoholic: false, alcoholABV: 0.05)
        let entry = DrinkEntry(id: id, amount: DrinkAmount(value: 330, unit: .milliliters),
                               date: date, catalogueSnapshot: facts)
        guard case let .sample(sample) = HealthSampleMapping.resolve(entry, eligibleTypes: [type])[type] else {
            throw HealthExportFailure.invalidPayload
        }
        return sample
    }
}

// MARK: - Local verification

extension HealthProbeSample {
    enum Check: CaseIterable {
        case identifier, sourceAndTime, combined
    }

    /// Only the current app and its configured companion may own a verified test sample.
    static func permitsDeletion(sourceID: String, appID: String?, companionID: String?) -> Bool {
        guard !sourceID.isEmpty, let appID, !appID.isEmpty else { return false }
        return sourceID == appID || sourceID == companionID
    }

    var identityPredicate: NSPredicate {
        HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                    allowedValues: [target.syncIdentifier])
    }

    /// Isolate the two parts of the cleanup predicate without broadening deletion scope.
    /// The caller also restricts every query to the selected quantity type.
    func predicate(for check: Check, appSource: NSPredicate) -> NSPredicate {
        switch check {
        case .identifier:
            return identityPredicate
        case .sourceAndTime:
            let window = HKQuery.predicateForSamples(withStart: date.addingTimeInterval(-1),
                end: date.addingTimeInterval(1), options: [.strictStartDate, .strictEndDate])
            return NSCompoundPredicate(andPredicateWithSubpredicates: [appSource, window])
        case .combined:
            return NSCompoundPredicate(andPredicateWithSubpredicates: [appSource, identityPredicate])
        }
    }

    enum Verification: Equatable {
        case matched, missing, multiple, mismatch
    }

    /// Compare local matches with the original synthetic facts, allowing for timestamp rounding.
    func verify(_ matches: [HKQuantitySample]) throws -> Verification {
        guard let sample = matches.first else { return .missing }
        guard matches.count == 1 else { return .multiple }
        let spec = try specification()
        let unit: HKUnit = switch spec.unit {
        case .milliliters: .literUnit(with: .milli)
        case .milligrams: .gramUnit(with: .milli)
        case .count: .count()
        }
        guard sample.metadata?[HKMetadataKeySyncIdentifier] as? String == spec.syncIdentifier,
              sample.quantity.is(compatibleWith: unit),
              abs(sample.quantity.doubleValue(for: unit) - spec.quantity) < 0.000001,
              abs(sample.startDate.timeIntervalSince(date)) < 1,
              abs(sample.endDate.timeIntervalSince(date)) < 1 else { return .mismatch }
        return .matched
    }
}
#endif
