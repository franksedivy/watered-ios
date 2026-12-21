import Testing
@testable import Watered

@MainActor
struct WatchPairingObserverTests {
    @Test func waitsForConfirmedPairingAndRetainsItDuringReactivation() {
        let observer = WatchPairingObserver()
        #expect(!observer.isPaired)
        observer.updatePairing(isActivated: false, isPaired: true)
        #expect(!observer.isPaired)
        observer.updatePairing(isActivated: true, isPaired: true)
        #expect(observer.isPaired)
        observer.updatePairing(isActivated: false, isPaired: false)
        #expect(observer.isPaired)
        observer.updatePairing(isActivated: true, isPaired: false)
        #expect(!observer.isPaired)
    }
}
