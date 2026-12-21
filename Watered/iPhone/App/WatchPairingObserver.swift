import Foundation
import Observation
import WatchConnectivity

/// Observes pairing on iPhone, independently of reachability or Watch app installation.
/// Keeps the last confirmed state while the session reactivates during a Watch switch.
@MainActor
@Observable
final class WatchPairingObserver: NSObject, WCSessionDelegate {
    static let shared = WatchPairingObserver()
    private(set) var isPaired = false

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState == .activated {
            updatePairing(isActivated: true, isPaired: session.isPaired)
        } else {
            session.activate()
        }
    }

    /// Only an activated session can confirm pairing; disconnected is not unpaired.
    ///
    /// - Parameters:
    ///   - isActivated: Whether the session can currently report a reliable pairing state.
    ///   - isPaired: Pairing reported by the phone, independent of Watch reachability.
    func updatePairing(isActivated: Bool, isPaired: Bool) {
        guard isActivated else { return }
        self.isPaired = isPaired
    }

    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.start() }
    }

    private func refresh() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        updatePairing(isActivated: true, isPaired: session.isPaired)
    }
}
