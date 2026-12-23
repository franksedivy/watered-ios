import Foundation

/// Selects one coherent preference record without deleting duplicates or rewriting history.
///
/// Explicit/legacy preferences outrank untouched first-run defaults, then the latest edit
/// wins. Equal timestamps use stable stored values, never fetch order or device-local IDs.
/// Identical candidates are interchangeable. This resolves duplicate records, not CloudKit
/// field-level merging of concurrent writes to the same record.
@MainActor
enum AppSettingsResolver {
    #if DEBUG
    private static var lastDuplicateMessage: String?
    #endif

    /// Finds the preferred valid record without mutating it or saving a context.
    ///
    /// - Parameter records: Settings available locally, in any arrival or fetch order.
    /// - Returns: One whole record, or nil if none has valid units, a positive finite goal
    ///   and finite timestamps. Amount and unit always come from the same record.
    static func preferred(in records: [PersistentAppSettings]) -> PersistentAppSettings? {
        let selected = records.filter {
            $0.appSettings() != nil && $0.dailyGoalValue.isFinite && $0.dailyGoalValue > 0
                && $0.createdAt.timeIntervalSince1970.isFinite
                && $0.updatedAt.timeIntervalSince1970.isFinite
        }.max(by: precedes)
        #if DEBUG
        let message = records.count <= 1 ? nil : (selected == nil
            ? "Settings duplicates: no valid preference."
            : "Settings duplicates: preferred record selected.")
        if let message, message != lastDuplicateMessage { wateredLog(message) }
        lastDuplicateMessage = message
        #endif
        return selected
    }

    /// Orders valid candidates by user intent, edit time and a stable semantic tie-breaker.
    /// - Parameters:
    ///   - lhs: The first valid record.
    ///   - rhs: The second valid record.
    /// - Returns: True when the first record has lower preference than the second.
    private static func precedes(_ lhs: PersistentAppSettings, _ rhs: PersistentAppSettings) -> Bool {
        if lhs.hasUserEdits != rhs.hasUserEdits { return !lhs.hasUserEdits }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        if lhs.dailyGoalValue != rhs.dailyGoalValue { return lhs.dailyGoalValue < rhs.dailyGoalValue }
        if lhs.dailyGoalUnitID != rhs.dailyGoalUnitID { return lhs.dailyGoalUnitID < rhs.dailyGoalUnitID }
        if lhs.displayUnitID != rhs.displayUnitID { return lhs.displayUnitID < rhs.displayUnitID }
        let leftSelection = lhs.watchDrinkIDs.sorted().joined(separator: "\n")
        let rightSelection = rhs.watchDrinkIDs.sorted().joined(separator: "\n")
        if leftSelection != rightSelection { return leftSelection < rightSelection }
        return lhs.id < rhs.id
    }
}
