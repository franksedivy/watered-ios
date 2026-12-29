import HealthKit

/// No read scopes. Query only the local job’s quantity type and sync identifier.
nonisolated enum VerifiedHealthDeletion {
    struct Match {
        let sample: HKQuantitySample
        let sourceID: String
        let sourcePredicate: NSPredicate
    }

    /// Keep HealthKit objects on the service executor. The worker receives only an outcome.
    @concurrent static func remove(_ target: HealthDeletionTarget, store: HKHealthStore) async throws {
        guard let spec = target.sample, target.isValid else { throw HealthExportFailure.invalidPayload }
        let expected = try HealthSampleFactory.makeSample(from: spec)
        let type = expected.quantityType
        guard store.authorizationStatus(for: type) == .sharingAuthorized else {
            throw HealthExportFailure.authorization
        }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: identity(target))],
            sortDescriptors: [], limit: 2)
        let matches = try await query.result(for: store).map { sample in
            let source = sample.sourceRevision.source
            return Match(sample: sample, sourceID: source.bundleIdentifier,
                         sourcePredicate: HKQuery.predicateForObjects(from: source))
        }
        let predicate = try verifiedPredicate(target, matches: matches, appID: Bundle.main.bundleIdentifier,
            companionID: Bundle.main.object(forInfoDictionaryKey: "WKCompanionAppBundleIdentifier") as? String)
        try Task.checkCancellation()
        guard store.authorizationStatus(for: type) == .sharingAuthorized else {
            throw HealthExportFailure.authorization
        }
        let count = try await store.deleteObjects(of: type, predicate: predicate)
        try confirm(count)
    }

    static func confirm(_ count: Int) throws {
        guard count != 0 else { throw HealthExportFailure.unconfirmedRemoval }
        guard count == 1 else { throw HealthExportFailure.invalidPayload }
    }

    static func identity(_ target: HealthDeletionTarget) -> NSPredicate {
        HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                    allowedValues: [target.syncIdentifier])
    }

    /// Pin the matched UUID as well as source and sync ID so a replacement between
    /// the query and deletion cannot be removed by the earlier decision.
    static func verifiedPredicate(_ target: HealthDeletionTarget, matches: [Match],
                                  appID: String?, companionID: String?) throws -> NSPredicate {
        guard let match = matches.first else { throw HealthExportFailure.unconfirmedRemoval }
        guard matches.count == 1, let appID, !appID.isEmpty, !match.sourceID.isEmpty,
              match.sourceID == appID || match.sourceID == companionID,
              target.isValid, let spec = target.sample,
              let expected = try? HealthSampleFactory.makeSample(from: spec) else {
            throw HealthExportFailure.invalidPayload
        }
        let sample = match.sample
        let unit: HKUnit = switch spec.unit {
        case .milliliters: .literUnit(with: .milli)
        case .milligrams: .gramUnit(with: .milli)
        case .count: .count()
        }
        guard sample.quantityType == expected.quantityType,
              sample.metadata?[HKMetadataKeySyncIdentifier] as? String == target.syncIdentifier,
              (sample.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue == spec.syncVersion,
              sample.quantity.is(compatibleWith: unit),
              abs(sample.quantity.doubleValue(for: unit) - spec.quantity) < 0.000001,
              abs(sample.startDate.timeIntervalSince(spec.loggedAt)) < 1,
              abs(sample.endDate.timeIntervalSince(spec.loggedAt)) < 1 else {
            throw HealthExportFailure.invalidPayload
        }
        return NSCompoundPredicate(andPredicateWithSubpredicates: [
            match.sourcePredicate, identity(target), HKQuery.predicateForObject(with: sample.uuid)
        ])
    }
}
