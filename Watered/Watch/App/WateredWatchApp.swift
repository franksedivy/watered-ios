import SwiftData
import SwiftUI

/// Opens a dedicated local replica of shared iPhone history.
@main
struct WateredWatchApp: App {
    @State private var history = openHistory()

    /// Devices open the replica for the build environment. Simulators start with settings and no drinks.
    /// An opening failure leaves history unavailable without resetting storage or substituting fixtures.
    private static func openHistory() -> ModelContainer? {
        #if DEBUG
        let name = "WatchDevelopmentHistory"
        #else
        let name = "WatchProductionHistory"
        #endif

        let schema = Schema(SharedHistorySchema.models)
        #if targetEnvironment(simulator)
        let configuration = ModelConfiguration(name, schema: schema, isStoredInMemoryOnly: true,
            groupContainer: .none, cloudKitDatabase: .none)
        #else
        let configuration = ModelConfiguration(name, schema: schema, groupContainer: .none,
            cloudKitDatabase: .private(SharedHistorySchema.containerIdentifier))
        #endif
        #if targetEnvironment(simulator)
        let store = "simulator history"
        #else
        let store = "device iCloud history"
        #endif
        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            #if targetEnvironment(simulator)
            do {
                try WatchSimulatorHistory.prepareSettings(in: container)
                wateredLog("Watch | Storage | simulator history opened with settings")
            } catch {
                wateredLog("Watch | Storage | simulator history opened but settings failed to save")
                return nil
            }
            #else
            wateredLog("Watch | Storage | device iCloud history opened")
            #endif
            return container
        } catch {
            wateredLog("Watch | Storage | \(store) failed to open")
            return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            if let history {
                WatchSyncedTodayView(container: history)
            } else {
                ContentUnavailableView {
                    Label("iCloud history unavailable", systemImage: "icloud.slash")
                } actions: {
                    Button("Try again") { history = Self.openHistory() }
                }
            }
        }
    }
}
