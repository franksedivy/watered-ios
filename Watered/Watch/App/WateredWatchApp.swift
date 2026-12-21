import SwiftData
import SwiftUI

/// Opens a dedicated local replica of shared iPhone history.
@main
struct WateredWatchApp: App {
    private let history: ModelContainer?

    /// Devices open the replica for the build environment. Only simulators seed in-memory history.
    /// An opening failure leaves history unavailable without resetting storage or substituting fixtures.
    init() {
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
        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            #if targetEnvironment(simulator)
            try WatchSimulatorHistory.seed(in: container)
            #endif
            history = container
        } catch {
            wateredLog("Watch shared history failed to open.")
            history = nil
        }
    }

    var body: some Scene {
        WindowGroup {
            if let history {
                WatchSyncedTodayView(container: history)
            } else {
                ContentUnavailableView("iCloud history unavailable", systemImage: "icloud.slash")
            }
        }
    }
}
