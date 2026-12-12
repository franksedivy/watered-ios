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
    private let usesDevelopmentHistory: Bool
    /// Owns the selected history and device-local Health storage.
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
        let usesIsolatedStorage = configuration.usesInMemoryStorage
            || ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let legacyURL = PrimaryStoreConfiguration.configuration(inMemory: false).url
        let developmentDirectory = legacyURL.deletingLastPathComponent()
            .appendingPathComponent(AppStores.developmentHistoryDirectoryName, isDirectory: true)
        let hasDevelopmentHistory = !usesIsolatedStorage && ((try? AppStores.exists(developmentDirectory)) ?? true)
        #if DEBUG
        usesDevelopmentHistory = !usesIsolatedStorage && (hasDevelopmentHistory
            || ProcessInfo.processInfo.arguments.contains("-enableDevelopmentCloudHistory"))
        #else
        usesDevelopmentHistory = false
        #endif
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
            if usesDevelopmentHistory {
                let local = try Self.openDefaultStores(isolated: false, healthClient: healthClient)
                stores = try AppStores.openDevelopmentHistory(from: local, in: developmentDirectory,
                    cloud: .private(AppStores.developmentContainerIdentifier))
            } else {
                stores = try Self.openDefaultStores(isolated: usesIsolatedStorage, healthClient: healthClient)
            }
            #else
            stores = try Self.openDefaultStores(isolated: usesIsolatedStorage, healthClient: healthClient)
            #endif
        } catch {
            fatalError("Unable to open selected stores. No reset or personal fallback. Original local database retained.")
        }
        // A local-only launch can see an older snapshot after opting into Development.
        // Keep the worker from treating jobs for cloud-only drinks as deletions.
        let boundary = (usesDevelopmentHistory || hasDevelopmentHistory)
            ? SharedHistoryWrites(history: stores.history, health: stores.health, client: healthClient) : nil
        let worker: HealthExportCoordinator
        if let boundary {
            worker = boundary.worker
        } else {
            worker = HealthExportCoordinator(client: healthClient, beforeSave: beforeHealthSave)
            worker.attach(history: stores.history, health: stores.health)
        }
        #if DEBUG
        if usesDevelopmentHistory {
            boundary?.observeImports()
        }
        #endif
        _sharedHistoryWrites = State(initialValue: boundary)
        _widgetPublication = State(initialValue: usesIsolatedStorage ? nil : .production())
        _healthExport = State(initialValue: worker)
        _healthAuthorization = State(initialValue: HealthAuthorizationController(client: healthClient))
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
                WateredRootView(
                    analytics: analytics,
                    catalogueResult: catalogueResult,
                    beforeDrinkSave: saveFailureController.beforeDrinkSave,
                    beforeDisplayUnitSave: saveFailureController.beforeDisplayUnitSave
                )
                #else
                WateredRootView(analytics: analytics, catalogueResult: catalogueResult)
                #endif
            }
            .environment(\.appAnnouncement, announcement)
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

    private var announcement: AppAnnouncement? {
        #if DEBUG
        if usesDevelopmentHistory {
            return AppAnnouncement(title: "iCloud Development",
                message: "Local history was copied to the sync store. Your original database was kept.",
                systemImage: "icloud")
        }
        #endif
        return nil
    }
}
