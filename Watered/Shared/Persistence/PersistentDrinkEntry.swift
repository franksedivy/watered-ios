//
//  PersistentDrinkEntry.swift
//  Watered
//
//  Created by Frank Sedivy on 05/09/2026.
//

import Foundation
import SwiftData

/// Stores the immutable catalogue facts and metadata of a logged drink.
///
/// Snapshot fields retain their storage names and optional representation. Restoration
/// requires complete identity and version metadata; nil estimates remain valid unknowns.
@Model
final class PersistentDrinkEntry {
    var id: UUID = UUID()
    var volumeValue: Double = 0
    var unitID: String = "milliliters"
    var loggedAt: Date = Date()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var source: String = "manual"
    /// Hides all copies of this UUID. Replicas retain the marker so late arrivals stay hidden.
    /// Each iPhone tracks cleanup of its own Health writes separately from this timestamp.
    var deletedAt: Date? = nil

    // MARK: - Captured Catalogue Facts

    /// The saved catalogue identity, independent of the current catalogue.
    var catalogueDrinkID: String? = nil

    /// The name captured when logging, retained for unavailable drinks.
    var catalogueDrinkName: String? = nil

    /// The selected caffeine preparation's raw value.
    var caffeineVariantID: String? = nil

    /// The selected shot count, or nil when shots do not apply.
    var shotCount: Int? = nil

    /// The captured hydration estimate in millilitres; nil means unknown.
    var hydrationContribution: Double? = nil

    /// The captured caffeine estimate in milligrams; nil means unknown, zero means known zero.
    var caffeineAmount: Double? = nil

    /// Captured water content in millilitres; older rows remain unknown.
    var waterAmount: Double? = nil

    /// The catalogue content version used when logging.
    var catalogueVersion: String? = nil

    /// The calculation version used to produce the saved estimates.
    var calculationVersion: String? = nil

    /// The original JSON schema version, or nil for entries that did not capture it.
    var catalogueSchemaVersion: Int? = nil

    /// Optional additions allow existing stores to retain their original snapshots.
    var isNonAlcoholic: Bool? = nil
    var alcoholABV: Double? = nil
    var alcoholABVUpperBound: Double? = nil

    // MARK: - Initialisation

    /// Copies every stored field for the one-time store split, without remapping or saving.
    /// - Parameter record: The original persisted row, including incomplete or hidden facts.
    init(copying record: PersistentDrinkEntry) {
        self.id = record.id
        self.volumeValue = record.volumeValue
        self.unitID = record.unitID
        self.loggedAt = record.loggedAt
        self.createdAt = record.createdAt
        self.updatedAt = record.updatedAt
        self.source = record.source
        self.deletedAt = record.deletedAt
        self.catalogueDrinkID = record.catalogueDrinkID
        self.catalogueDrinkName = record.catalogueDrinkName
        self.caffeineVariantID = record.caffeineVariantID
        self.shotCount = record.shotCount
        self.hydrationContribution = record.hydrationContribution
        self.caffeineAmount = record.caffeineAmount
        self.waterAmount = record.waterAmount
        self.catalogueVersion = record.catalogueVersion
        self.calculationVersion = record.calculationVersion
        self.catalogueSchemaVersion = record.catalogueSchemaVersion
        self.isNonAlcoholic = record.isNonAlcoholic
        self.alcoholABV = record.alcoholABV
        self.alcoholABVUpperBound = record.alcoholABVUpperBound
    }

    /// Copies a logged entry and its captured snapshot into storage fields.
    ///
    /// - Parameter drinkEntry: The entry whose facts and metadata must be preserved.
    init(drinkEntry: DrinkEntry) {
        let snapshot = drinkEntry.catalogueSnapshot
        self.id = drinkEntry.id
        self.volumeValue = drinkEntry.amount.value
        self.unitID = drinkEntry.amount.unit.persistenceIdentifier
        self.loggedAt = drinkEntry.loggedAt
        self.createdAt = drinkEntry.createdAt
        self.updatedAt = drinkEntry.updatedAt
        self.source = drinkEntry.source.rawValue
        self.catalogueDrinkID = snapshot.drinkID
        self.catalogueDrinkName = snapshot.drinkName
        self.caffeineVariantID = snapshot.caffeineVariant.rawValue
        self.shotCount = snapshot.shotCount
        self.isNonAlcoholic = snapshot.isNonAlcoholic
        self.alcoholABV = snapshot.alcoholABV
        self.alcoholABVUpperBound = snapshot.alcoholABVUpperBound
        self.hydrationContribution = snapshot.hydrationContribution
        self.caffeineAmount = snapshot.caffeineAmount
        self.waterAmount = snapshot.waterAmount
        self.catalogueVersion = snapshot.catalogueVersion
        self.calculationVersion = snapshot.calculationVersion
        self.catalogueSchemaVersion = snapshot.catalogueSchemaVersion
    }

    // MARK: - History Restoration

    /// Selects one visible captured entry per UUID. Any retained deletion marker hides the group.
    ///
    /// - Parameter rows: All candidate copies, including marked rows, before filtering by visibility.
    /// - Returns: At most one restorable entry per unmarked identity, in unspecified order.
    @MainActor
    static func visibleEntries(in rows: [PersistentDrinkEntry]) -> [DrinkEntry] {
        Dictionary(grouping: rows, by: \.id).values.compactMap { copies in
            guard !copies.contains(where: { $0.deletedAt != nil }) else { return nil }
            return copies.compactMap { $0.drinkEntry() }.max { $0.updatedAt < $1.updatedAt }
        }
    }

    /// Restores a visible entry entirely from saved facts, without a catalogue lookup or recalculation.
    ///
    /// - Returns: The restored entry, or nil when the record is intentionally hidden by `deletedAt`,
    ///   has incomplete metadata or contains invalid stored values. A hidden record is not necessarily corrupt.
    /// - Important: This mapping does not mutate or delete stored records. Old development rows
    ///   without snapshots are not reinterpreted, and hidden records remain available for cleanup.
    func drinkEntry() -> DrinkEntry? {
        guard deletedAt == nil, let drinkID = catalogueDrinkID, !drinkID.isEmpty,
              let drinkName = catalogueDrinkName, !drinkName.isEmpty,
              let variantID = caffeineVariantID,
              let variant = CaffeineVariant(rawValue: variantID),
              let catalogueVersion, !catalogueVersion.isEmpty,
              let calculationVersion, !calculationVersion.isEmpty,
              let unit = LiquidUnit(persistenceIdentifier: unitID),
              let entrySource = DrinkEntrySource(rawValue: source),
              volumeValue.isFinite, volumeValue > 0
        else {
            return nil
        }

        if let hydrationContribution, !hydrationContribution.isFinite {
            return nil
        }
        if let caffeineAmount, !caffeineAmount.isFinite || caffeineAmount < 0 {
            return nil
        }
        if let waterAmount {
            let volume = VolumeCalculation.baseValue(from: DrinkAmount(value: volumeValue, unit: unit).volume)
            guard waterAmount.isFinite, waterAmount >= 0, volume.isFinite, waterAmount <= volume else { return nil }
        }
        if let shotCount, shotCount < 0 {
            return nil
        }

        for value in [alcoholABV, alcoholABVUpperBound].compactMap({ $0 }) {
            guard value.isFinite, (0...1).contains(value) else { return nil }
        }
        if isNonAlcoholic == true, alcoholABV != nil { return nil }

        let snapshot = DrinkCatalogueSnapshot(
            drinkID: drinkID,
            drinkName: drinkName,
            caffeineVariant: variant,
            shotCount: shotCount,
            hydrationContribution: hydrationContribution,
            caffeineAmount: caffeineAmount,
            catalogueVersion: catalogueVersion,
            calculationVersion: calculationVersion,
            catalogueSchemaVersion: catalogueSchemaVersion,
            waterAmount: waterAmount,
            isNonAlcoholic: isNonAlcoholic,
            alcoholABV: alcoholABV,
            alcoholABVUpperBound: alcoholABVUpperBound
        )
        return DrinkEntry(
            id: id,
            amount: DrinkAmount(value: volumeValue, unit: unit),
            date: loggedAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            source: entrySource,
            catalogueSnapshot: snapshot
        )
    }
}
