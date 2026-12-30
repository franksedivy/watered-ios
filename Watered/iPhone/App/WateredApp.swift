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
    @State private var reminders: HydrationReminderController?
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

    // MARK: - Initialisation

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
        let storesDirectory = legacyURL.deletingLastPathComponent()
        let developmentDirectory = storesDirectory
            .appendingPathComponent(AppStores.developmentHistoryDirectoryName, isDirectory: true)
        let productionDirectory = storesDirectory
            .appendingPathComponent(AppStores.productionHistoryDirectoryName, isDirectory: true)
        let hasDevelopmentHistory = !usesIsolatedStorage && ((try? AppStores.exists(developmentDirectory)) ?? true)
        #if DEBUG
        usesDevelopmentHistory = !usesIsolatedStorage && (hasDevelopmentHistory
            || ProcessInfo.processInfo.arguments.contains("-enableDevelopmentCloudHistory"))
        let syncDirectory = usesDevelopmentHistory ? developmentDirectory : nil
        #elseif targetEnvironment(simulator)
        usesDevelopmentHistory = false
        let syncDirectory: URL? = nil
        #else
        usesDevelopmentHistory = false
        let syncDirectory = usesIsolatedStorage ? nil : productionDirectory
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
        #if DEBUG
        let mode = AppStores.LaunchMode(isolated: usesIsolatedStorage, cloud: syncDirectory != nil)
        #endif
        do {
            let local = try Self.openDefaultStores(isolated: usesIsolatedStorage, healthClient: healthClient)
            if let syncDirectory {
                stores = try AppStores.openCloudHistory(from: local, in: syncDirectory,
                    cloud: .private(SharedHistorySchema.containerIdentifier))
            } else {
                stores = local
            }
            #if DEBUG
            wateredLog("iPhone | Storage | \(mode.rawValue) history opened")
            #endif
        } catch {
            #if DEBUG
            wateredLog("iPhone | Storage | \(mode.rawValue) history failed to open")
            #endif
            fatalError("Unable to open selected stores. No reset or personal fallback. Original local database retained.")
        }
        // A local-only launch can see an older snapshot, so missing cloud history cannot authorize cleanup.
        let hasProductionHistory = !usesIsolatedStorage && ((try? AppStores.exists(productionDirectory)) ?? true)
        let boundary = (syncDirectory != nil || hasDevelopmentHistory || hasProductionHistory)
            ? SharedHistoryWrites(history: stores.history, health: stores.health, client: healthClient) : nil
        let worker: HealthExportCoordinator
        if let boundary {
            worker = boundary.worker
        } else {
            worker = HealthExportCoordinator(client: healthClient, beforeSave: beforeHealthSave)
            worker.attach(history: stores.history, health: stores.health)
        }
        if syncDirectory != nil {
            boundary?.observeImports()
        }
        _sharedHistoryWrites = State(initialValue: boundary)
        _widgetPublication = State(initialValue: usesIsolatedStorage ? nil : .production())
        _healthExport = State(initialValue: worker)
        _reminders = State(initialValue: usesIsolatedStorage ? nil : HydrationReminderController())
        _healthAuthorization = State(initialValue: HealthAuthorizationController(client: healthClient))
        catalogueResult = Result { try DrinkCatalogueLoader().load() }

        #if DEBUG
        _saveFailureController = State(
            initialValue: DebugSaveFailureController(configuration: configuration)
        )
        #endif
    }
    
    // MARK: - Store Setup

    /// Opens the local migration source or a separate in-memory store for tests and previews.
    ///
    /// - Parameters:
    ///   - isolated: Use in-memory containers without opening personal stores.
    ///   - healthClient: Provides synthetic Health data only for an isolated Debug fixture.
    /// - Returns: The separate history and Health stores before any cloud selection.
    /// - Throws: A store opening, fixture preparation or migration error.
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
            .environment(reminders)
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                healthAuthorization.refreshAuthorization()
                Task { await reminders?.refresh() }
            }
        }
        .modelContainer(stores.history)
    }

    // MARK: - Sync Announcement

    private var announcement: AppAnnouncement? {
        if sharedHistoryWrites?.isImporting == true {
            return AppAnnouncement(title: "Fetching drinks from iCloud",
                message: "You can keep logging drinks while Watered syncs.",
                systemImage: "icloud.and.arrow.down")
        }
        #if DEBUG
        if usesDevelopmentHistory {
            return AppAnnouncement(title: "iCloud Development",
                message: "Local history was copied to the sync store. Your original database was kept.",
                systemImage: "icloud", isDevelopmentBanner: true)
        }
        #endif
        return nil
    }
}
