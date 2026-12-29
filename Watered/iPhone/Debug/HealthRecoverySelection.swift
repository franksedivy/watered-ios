#if DEBUG
import Foundation
import SwiftData

/// Immutable preview of acknowledged exports; date bounds are half-open in the chosen calendar.
struct HealthRecoverySelection: Equatable {
    enum Exclusion: String, CaseIterable {
        case outsideRange = "Outside selected dates"
        case missingDrink = "Missing or deleted drink"
        case notAcknowledged = "Not an acknowledged upload"
        case invalid = "Invalid or unsupported payload"
    }
    let interval: DateInterval
    let specifications: [HealthSampleSpecification]
    let excluded: [Exclusion: Int]

    var counts: [HealthWriteType: Int] {
        Dictionary(grouping: specifications, by: \.type).mapValues(\.count)
    }
}

/// Fetches committed snapshots only. Never saves, recalculates estimates, or changes acknowledgement state.
@MainActor
enum HealthRecoverySelectionReader {
    /// Reads acknowledged local exports alongside their corresponding history records.
    /// - Parameters:
    ///   - container: Health work container (or the legacy combined container).
    ///   - interval: Half-open date bounds for recorded drinks.
    ///   - history: Separate history container; nil retains combined-store test compatibility.
    ///   - owner: Ignore imported or unbound jobs, including for manual Debug recovery.
    /// - Returns: Eligible frozen specifications and exclusion counts, without mutation.
    /// - Throws: Fetch, invalid-range or duplicate-identity errors.
    static func read(in container: ModelContainer, interval: DateInterval, history: ModelContainer? = nil,
                     owner: HealthQueueOwner = .isolated) throws -> HealthRecoverySelection {
        guard interval.start < interval.end else { throw HealthRecoveryFailure.selectionChanged }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let drinks = try ModelContext(history ?? container).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let grouped = Dictionary(grouping: drinks, by: \.id)
        let rows = try context.fetch(FetchDescriptor<PersistentHealthExport>())
        var selected: [HealthSampleSpecification] = []
        var excluded: [HealthRecoverySelection.Exclusion: Int] = [:]
        for row in rows where owner.owns(row.ownerID) {
            guard let matches = grouped[row.entryID], matches.count == 1,
                  let drink = matches.first, drink.deletedAt == nil else {
                excluded[.missingDrink, default: 0] += 1
                continue
            }
            guard drink.loggedAt >= interval.start, drink.loggedAt < interval.end else {
                excluded[.outsideRange, default: 0] += 1
                continue
            }
            guard row.operation == "upload", row.status == "succeeded", row.mayHaveWritten else {
                excluded[.notAcknowledged, default: 0] += 1
                continue
            }
            guard let payload = row.payload,
                  let spec = try? JSONDecoder().decode(HealthSampleSpecification.self, from: payload),
                  spec.entryID == drink.id, spec.loggedAt == drink.loggedAt,
                  spec.source.rawValue == drink.source,
                  spec.type.rawValue == row.typeID, spec.syncIdentifier == row.identity,
                  spec.syncVersion == row.syncVersion, spec.policyVersion == row.policyVersion,
                  (try? HealthSampleFactory.makeSample(from: spec)) != nil else {
                excluded[.invalid, default: 0] += 1
                continue
            }
            selected.append(spec)
        }
        guard Set(selected.map(\.syncIdentifier)).count == selected.count else {
            throw HealthRecoveryFailure.duplicate
        }
        return HealthRecoverySelection(interval: interval,
            specifications: selected.sorted { $0.syncIdentifier < $1.syncIdentifier }, excluded: excluded)
    }
}
#endif
