#if targetEnvironment(simulator)
import Foundation
import SwiftData

/// The simulator has no iCloud replica. Today needs settings even with an empty drink list.
enum WatchSimulatorHistory {
    /// - Parameter container: The fresh in-memory store created at launch.
    /// - Throws: A save error if the simulator settings cannot be committed.
    @MainActor
    static func prepareSettings(in container: ModelContainer) throws {
        let context = ModelContext(container)
        context.insert(PersistentAppSettings(displayUnitID: LiquidUnit.milliliters.persistenceIdentifier,
            dailyGoalValue: 2100, dailyGoalUnitID: LiquidUnit.milliliters.persistenceIdentifier))
        try context.save()
    }
}
#endif
