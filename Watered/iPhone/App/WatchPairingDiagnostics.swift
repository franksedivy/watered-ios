#if DEBUG
/// Tracks observation separately from the last confirmed pairing used by Profile.
struct WatchPairingDiagnostics {
    enum Status: String {
        case unsupported = "observation unavailable"
        case activationFailed = "activation failed"
        case paired = "paired"
        case unpaired = "not paired"
    }

    private var lastStatus: Status?

    mutating func report(_ status: Status, log: (String) -> Void = wateredLog) {
        guard status != lastStatus else { return }
        lastStatus = status
        log("iPhone | Watch pairing | \(status.rawValue)")
    }
}
#endif
