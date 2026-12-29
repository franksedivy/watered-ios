extension HealthExportCoordinator {
    /// Profile reports only a committed off-to-on transition, without Health details.
    func setEnabled(_ enabled: Bool, analytics: (any AnalyticsClient)?) throws {
        if try setEnabled(enabled) { analytics?.track(.appleHealthSyncEnabled) }
    }
}

/// Optional Health context can change confirmation copy, never veto a local deletion.
enum HealthDeletionNotice {
    case none, cleanup, unavailable

    @MainActor static func resolve(analytics: any AnalyticsClient, lookup: () throws -> Bool) -> Self {
        do { return try lookup() ? .cleanup : .none }
        catch {
            analytics.track(.appleHealthDeletionNoticeFallback)
            return .unavailable
        }
    }
}
