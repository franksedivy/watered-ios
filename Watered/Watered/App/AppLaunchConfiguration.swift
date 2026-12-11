//
//  AppLaunchConfiguration.swift
//  Watered
//
//  Created by Frank Sedivy on 04/10/2026.
//

/// Interprets launch arguments for isolated UI testing.
///
/// Failure simulation requires in-memory storage. Release builds ignore all test arguments
/// and use normal persistent storage.
struct AppLaunchConfiguration {
    /// Persistent synthetic Development cloud app mode, never personal storage.
    let usesCloudHistoryCheck: Bool

    /// Runs the persistent Development mode with a synthetic local migration source.
    let usesCloudMigrationCheck: Bool

    /// Opens the populated synthetic existing-install startup rehearsal.
    let usesExistingInstallMigrationCheck: Bool
    /// Stops once after committing the synthetic history merge.
    let interruptsExistingInstallMigration: Bool

    /// Debug-only app-flow check; forces isolated storage and fake Health.
    let usesSharedHistoryCheck: Bool

    /// Fake permission state, available only in isolated Debug launches.
    let healthTestScenario: String?

    /// Whether the app should use an isolated, in-memory store.
    let usesInMemoryStorage: Bool
    
    /// Whether the first drink save should fail before saving.
    let shouldFailFirstDrinkSave: Bool
    
    /// Whether the first display-unit save should fail before saving.
    let shouldFailFirstDisplayUnitSave: Bool
    
    /// Creates a configuration from the supplied launch arguments.
    ///
    /// Supplying arguments explicitly keeps configuration tests independent of the running process.
    ///
    /// - Parameter arguments: The arguments supplied when launching the app.
    init(arguments: [String]) {
        #if DEBUG
        usesCloudMigrationCheck = arguments.contains("-debugCloudMigrationCheck")
        usesExistingInstallMigrationCheck = arguments.contains("-debugExistingInstallMigrationCheck")
        interruptsExistingInstallMigration = usesExistingInstallMigrationCheck
            && arguments.contains("-debugInterruptExistingInstallMigration")
        usesCloudHistoryCheck = usesExistingInstallMigrationCheck || usesCloudMigrationCheck
            || arguments.contains("-debugCloudHistoryCheck")
        usesSharedHistoryCheck = usesCloudHistoryCheck || arguments.contains("-debugSharedHistoryCheck")
        let usesIsolatedStorage = usesSharedHistoryCheck || arguments.contains("-uiTestingInMemory")
        
        healthTestScenario = usesSharedHistoryCheck ? "sharedHistory" : usesIsolatedStorage
            ? arguments.first(where: { $0.hasPrefix("-uiTestingHealth=") })?
                .split(separator: "=").last.map(String.init)
            : nil
        usesInMemoryStorage = usesIsolatedStorage && !usesCloudHistoryCheck
        shouldFailFirstDrinkSave = usesIsolatedStorage
            && arguments.contains("-uiTestingFailFirstDrinkSave")
        shouldFailFirstDisplayUnitSave = usesIsolatedStorage
            && arguments.contains("-uiTestingFailFirstDisplayUnitSave")
        #else
        usesExistingInstallMigrationCheck = false
        interruptsExistingInstallMigration = false
        usesCloudMigrationCheck = false
        usesCloudHistoryCheck = false
        usesSharedHistoryCheck = false
        healthTestScenario = nil
        usesInMemoryStorage = false
        shouldFailFirstDrinkSave = false
        shouldFailFirstDisplayUnitSave = false
        #endif
    }
}
