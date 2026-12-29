//
//  WateredDebug.swift
//  Watered
//
//  Created by Frank Sedivy on 01/07/2026.
//

import Foundation

#if DEBUG
import OSLog

nonisolated private let wateredDebugLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.franksedivy.watered-ios",
    category: "debug"
)
#endif

/// Logs the calling thread and a public message in Debug. Release discards it.
/// Callers must supply non-personal diagnostics because the message is not redacted.
nonisolated func wateredLog(_ message: String) {
    #if DEBUG
    let thread = Thread.isMainThread ? "🟦 [main]" : "🟪 [background]"
    wateredDebugLogger.debug("\(thread, privacy: .public) \(message, privacy: .public)")
    #endif
}
