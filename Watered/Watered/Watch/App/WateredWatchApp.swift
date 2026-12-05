import SwiftUI

@main
struct WateredWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchTodayView(sample: initialSample) }
    }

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
