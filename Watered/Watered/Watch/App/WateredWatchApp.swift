import SwiftData
import SwiftUI

/// Opens a dedicated local replica of shared iPhone history.
@main
struct WateredWatchApp: App {
    private let history: ModelContainer?
    private let sample: WatchTodaySample?

    init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--watch-sample"),
           arguments.indices.contains(index + 1),
           let sample = WatchTodaySample(rawValue: arguments[index + 1]) {
            self.sample = sample
            history = nil
            return
        }
        let name = "WatchDevelopmentHistory"
        #else
        let name = "WatchProductionHistory"
        #endif

        sample = nil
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
            try WatchTodaySample.seedSimulatorHistory(in: container)
            #endif
            history = container
        } catch {
            wateredLog("Watch shared history failed to open.")
            history = nil
        }
    }

    var body: some Scene {
        WindowGroup {
            if let sample {
                WatchTodayView(sample: sample)
            } else if let history {
                WatchSyncedTodayView(container: history)
            } else {
                ContentUnavailableView("iCloud history unavailable", systemImage: "icloud.slash")
            }
        }
    }
}
