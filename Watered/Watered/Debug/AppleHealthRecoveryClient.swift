#if DEBUG
import HealthKit
import UIKit

/// Debug-only current-source lookup and write boundary. No permission prompts, deletion, or broad history reads.
@MainActor
final class AppleHealthRecoveryClient: HealthRecoveryClient {
    private let store = HKHealthStore()
    private let enabled: Bool

    /// Disable real Health I/O for the app's isolated test/preview clients.
    init(enabled: Bool) { self.enabled = enabled }

    func match(_ spec: HealthSampleSpecification) async throws -> HealthRecoveryMatch {
        try checkAccess(spec)
        let type = quantityType(spec.type)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [spec.syncIdentifier])
        ])
        let samples: [HKSample] = try await withCheckedThrowingContinuation { continuation in
            store.execute(HKSampleQuery(sampleType: type, predicate: predicate,
                limit: 2, sortDescriptors: nil) { _, samples, error in
                if error != nil { continuation.resume(throwing: HealthRecoveryFailure.query) }
                else if let samples { continuation.resume(returning: samples) }
                else { continuation.resume(throwing: HealthRecoveryFailure.query) }
            })
        }
        // Own-source queries are readable with write authorization. Recheck it and protection after suspension.
        try checkAccess(spec)
        guard samples.count <= 1 else { throw HealthRecoveryFailure.duplicate }
        guard let sample = samples.first else { return .missing }
        guard let quantity = sample as? HKQuantitySample else { throw HealthRecoveryFailure.conflict }
        try Self.validate(quantity, against: spec)
        return .matching
    }

    func save(_ spec: HealthSampleSpecification) async throws {
        try checkAccess(spec)
        let sample: HKQuantitySample
        do { sample = try HealthSampleFactory.makeSample(from: spec) }
        catch { throw HealthRecoveryFailure.conflict }
        do { try await store.save(sample) }
        catch { throw HealthRecoveryFailure.save }
    }

    private func checkAccess(_ spec: HealthSampleSpecification) throws {
        guard enabled, HKHealthStore.isHealthDataAvailable(), UIApplication.shared.isProtectedDataAvailable,
              UIApplication.shared.applicationState == .active else { throw HealthRecoveryFailure.unavailable }
        guard store.authorizationStatus(for: quantityType(spec.type)) == .sharingAuthorized else {
            throw HealthRecoveryFailure.authorization
        }
    }

    private func quantityType(_ type: HealthWriteType) -> HKQuantityType {
        switch type {
        case .water: HKQuantityType(.dietaryWater)
        case .caffeine: HKQuantityType(.dietaryCaffeine)
        case .alcohol: HKQuantityType(.numberOfAlcoholicBeverages)
        }
    }

    /// Shared by adapter tests; accepts only the original type, quantity, dates and sync metadata.
    static func validate(_ sample: HKQuantitySample, against spec: HealthSampleSpecification) throws {
        let unit: HKUnit
        let type: HKQuantityType
        switch spec.type {
        case .water: unit = .literUnit(with: .milli); type = HKQuantityType(.dietaryWater)
        case .caffeine: unit = .gramUnit(with: .milli); type = HKQuantityType(.dietaryCaffeine)
        case .alcohol: unit = .count(); type = HKQuantityType(.numberOfAlcoholicBeverages)
        }
        guard sample.quantityType == type, sample.quantity.is(compatibleWith: unit),
              abs(sample.quantity.doubleValue(for: unit) - spec.quantity) <= max(1e-9, abs(spec.quantity) * 1e-9),
              abs(sample.startDate.timeIntervalSince(spec.loggedAt)) < 0.001,
              abs(sample.endDate.timeIntervalSince(spec.loggedAt)) < 0.001,
              sample.metadata?[HKMetadataKeySyncIdentifier] as? String == spec.syncIdentifier,
              (sample.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue == spec.syncVersion else {
            throw HealthRecoveryFailure.conflict
        }
    }
}
#endif
