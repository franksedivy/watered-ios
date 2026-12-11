//
//  WateredApp.swift
//  Watered
//
//  Created by Frank Sedivy on 26/06/2026.
//

import SwiftUI
import SwiftData

@main
struct WateredApp: App {
    
    @Environment(\.scenePhase) private var scenePhase
    @State private var widgetPublication: WidgetPublicationCoordinator?
    @State private var sharedHistoryWrites: SharedHistoryWrites?
    @State private var healthExport: HealthExportCoordinator
    @State private var healthAuthorization: HealthAuthorizationController

    // MARK: - Dependencies
    
    /// Selects the analytics implementation for the current build.
    ///
    /// Debug builds report events through the local debug log.
    /// Release builds discard events. Neither implementation sends network data.
    private var analytics: any AnalyticsClient {
        #if DEBUG
        return DebugAnalyticsClient()
        #else
        return NoOpAnalyticsClient()
        #endif
    }
    
    // MARK: - Launch Configuration

    /// Determines storage and test behaviour from this launch's arguments.
    private let launchConfiguration: AppLaunchConfiguration
    /// Owns local history and device-local Health storage, with CloudKit disabled.
    private let stores: AppStores

    /// The bundled catalogue is loaded once; a failure must not prevent history access.
    private let catalogueResult: Result<DrinkCatalogue, Error>

    #if DEBUG
    /// Retains one failure controller across SwiftUI view updates.
    @State private var saveFailureController: DebugSaveFailureController
    #endif

    /// Reads launch configuration and creates Debug-only failure state.
    @MainActor
    init() {
        let configuration = AppLaunchConfiguration(
            arguments: ProcessInfo.processInfo.arguments
        )
        let usesIsolatedStorage = configuration.usesSharedHistoryCheck || configuration.usesInMemoryStorage
            || ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        var healthClient: any HealthExportClient = usesIsolatedStorage ? FakeHealthKitClient() : AppleHealthKitClient()
        var beforeHealthSave: () throws -> Void = {}
        #if DEBUG
        if usesIsolatedStorage, let scenario = configuration.healthTestScenario {
            let fixture = DebugHealthUITestClient(scenario: scenario)
            healthClient = fixture
            beforeHealthSave = fixture.beforeSave
        }
        #endif
        do {
            #if DEBUG
            if configuration.usesExistingInstallMigrationCheck {
                let base = try FileManager.default.url(for: .applicationSupportDirectory,
                    in: .userDomainMask, appropriateFor: nil, create: true)
                let delayedImport: AppStores.DelayedImportPhase? = configuration.preparesMarkedStartupOverlap
                    ? .prepare : (configuration.usesDelayedImportMigrationCheck ? .receive : nil)
                let folder = delayedImport == nil
                    ? "SyntheticExistingInstallMigration-v1" : "SyntheticDelayedImportMigration-v1"
                stores = try AppStores.openExistingInstallRehearsal(
                    in: base.appendingPathComponent(folder, isDirectory: true),
                    cloud: .private(CloudKitDevelopmentDiagnostic.containerIdentifier),
                    interruptAfterCommit: configuration.interruptsExistingInstallMigration,
                    delayedImport: delayedImport)
            } else if configuration.usesCloudHistoryCheck {
                stores = try AppStores.isolatedDevelopmentCloud(
                    migratingSyntheticHistory: configuration.usesCloudMigrationCheck)
            } else {
                stores = try Self.openDefaultStores(isolated: usesIsolatedStorage, healthClient: healthClient)
            }
            #else
            stores = try Self.openDefaultStores(isolated: usesIsolatedStorage, healthClient: healthClient)
            #endif
        } catch {
            #if DEBUG
            if case AppStores.RehearsalInterruption.afterCommit = error {
                fatalError("Synthetic existing-install migration stopped after commit. Relaunch with the same arguments.")
            }
            #endif
            fatalError("Unable to open selected stores. No reset or personal fallback. Original local database retained.")
        }
        let boundary = configuration.usesSharedHistoryCheck
            ? SharedHistoryWrites(history: stores.history, health: stores.health, client: healthClient) : nil
        let worker: HealthExportCoordinator
        if let boundary {
            worker = boundary.worker
            wateredLog("Isolated app shared-history check active; fake Health and no widget publication.")
        } else {
            worker = HealthExportCoordinator(client: healthClient, beforeSave: beforeHealthSave)
            worker.attach(history: stores.history, health: stores.health)
        }
        #if DEBUG
        if configuration.usesCloudHistoryCheck && !configuration.preparesMarkedStartupOverlap { boundary?.observeImports() }
        #endif
        _sharedHistoryWrites = State(initialValue: boundary)
        _widgetPublication = State(initialValue: usesIsolatedStorage ? nil : .production())
        _healthExport = State(initialValue: worker)
        _healthAuthorization = State(initialValue: HealthAuthorizationController(client: healthClient))
        launchConfiguration = configuration
        catalogueResult = Result { try DrinkCatalogueLoader().load() }

        #if DEBUG
        _saveFailureController = State(
            initialValue: DebugSaveFailureController(configuration: configuration)
        )
        #endif
    }
    
    /// Selects existing local/preview storage; cloud-check mode bypasses this function entirely.
    @MainActor
    private static func openDefaultStores(isolated: Bool, healthClient: any HealthExportClient) throws -> AppStores {
        if isolated {
            let legacy = try ModelContainer(for: PrimaryStoreConfiguration.schema,
                configurations: PrimaryStoreConfiguration.configuration(inMemory: true))
            #if DEBUG
            if let fixture = healthClient as? DebugHealthUITestClient {
                try fixture.seed(in: ModelContext(legacy))
            }
            #endif
            return try AppStores.inMemory(copying: legacy)
        } else {
            let legacyURL = PrimaryStoreConfiguration.configuration(inMemory: false).url
            return try AppStores.open(legacyURL: legacyURL,
                directory: legacyURL.deletingLastPathComponent().appendingPathComponent("WateredStores-v1"))
        }
    }

    // MARK: - Body
    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let id = stores.preparedStartupOverlapID {
                    ContentUnavailableView {
                        Label("Marked overlap prepared", systemImage: "icloud.and.arrow.up")
                    } description: {
                        Text("Check Development CloudKit for the marked 619 ml record before starting the receiver.")
                        Text(id.uuidString).textSelection(.enabled)
                    }
                } else {
                    WateredRootView(
                        analytics: analytics,
                        catalogueResult: catalogueResult,
                        beforeDrinkSave: saveFailureController.beforeDrinkSave,
                        beforeDisplayUnitSave: saveFailureController.beforeDisplayUnitSave
                    )
                }
                #else
                WateredRootView(analytics: analytics, catalogueResult: catalogueResult)
                #endif
            }
            .environment(\.appAnnouncement, launchConfiguration.usesSharedHistoryCheck
                ? AppAnnouncement(
                    title: launchConfiguration.usesDelayedImportMigrationCheck ? "Delayed import rehearsal"
                        : launchConfiguration.usesExistingInstallMigrationCheck ? "Migration rehearsal"
                        : launchConfiguration.usesCloudHistoryCheck ? "Development cloud" : "Local test mode",
                    message: launchConfiguration.usesCloudHistoryCheck
                        ? "Test history persists across launches. Apple Health is simulated."
                        : "Test history resets on launch. Apple Health is simulated.",
                    systemImage: launchConfiguration.usesCloudHistoryCheck ? "icloud" : "internaldrive")
                : nil)
            .environment(sharedHistoryWrites)
            .environment(stores)
            .environment(widgetPublication)
            .environment(healthExport)
            .environment(healthAuthorization)
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { healthAuthorization.refreshAuthorization() }
            }
        }
        .modelContainer(stores.history)
    }
}
