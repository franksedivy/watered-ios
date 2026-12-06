import SwiftUI

/// Entry point for the sample-driven Watch app with independent local storage and no synchronization.
@main
struct WateredWatchApp: App {
    private let localStore: WatchLocalStore

    /// Opens the Watch sandbox store; isolated previews never open personal storage.
    init() {
        do {
            localStore = try WatchLocalStore(inMemory:
                ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1")
        } catch {
            fatalError("Unable to open Watch local storage. No data has been reset.")
        }
    }

    /// The Today review scene, initialized from the optional Debug fixture argument.
    var body: some Scene {
        WindowGroup { WatchTodayView(sample: initialSample) }
    }

    /// Reads --watch-sample followed by an exact fixture name in Debug builds.
    /// Missing, unrecognized or incomplete arguments fall back to Partial; Release always uses Partial.
    private var initialSample: WatchTodaySample {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--watch-sample"),
           arguments.indices.contains(index + 1),
           let sample = WatchTodaySample(rawValue: arguments[index + 1]) {
            return sample
        }
        #endif
        return .partial
    }
}
