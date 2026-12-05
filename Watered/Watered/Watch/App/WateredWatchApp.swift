import SwiftUI

/// Entry point for the sample-only Watch app; owns no storage or synchronization.
@main
struct WateredWatchApp: App {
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
