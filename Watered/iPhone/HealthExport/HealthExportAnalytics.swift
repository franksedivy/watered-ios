extension HealthExportCoordinator {
    /// Profile reports only a committed off-to-on transition, without Health details.
    func setEnabled(_ enabled: Bool, analytics: (any AnalyticsClient)?) throws {
        if try setEnabled(enabled) { analytics?.track(.appleHealthSyncEnabled) }
    }
}
