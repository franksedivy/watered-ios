#if DEBUG
import SwiftUI

/// A process-local pause for signed-device checks. Never changes grants or persisted work.
@MainActor @Observable
final class DebugHealthStall {
    static let shared = DebugHealthStall()

    private(set) var isArmed = false
    private(set) var started: ContinuousClock.Instant?
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    var heldCount: Int { waiters.count }

    func arm() {
        isArmed = true
    }

    /// The permission controller and export worker each coalesce their own requests.
    /// Keep both suspended across navigation and scene changes until explicitly released.
    func waitIfArmed(_ check: Check) async {
        guard isArmed else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            if started == nil { started = .now }
            wateredLog("Health test | Holding \(check.rawValue)")
        }
    }

    enum Check: String {
        case permission = "permission refresh"
        case worker = "worker access"
    }

    func resume() {
        isArmed = false
        if let started {
            let elapsed = started.duration(to: .now)
            wateredLog("Health test | Released after \(elapsed)")
        }
        started = nil
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

struct DebugHealthStallSection: View {
    private let stall = DebugHealthStall.shared

    var body: some View {
        Section {
            if let started = stall.started {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text("Paused for \(started.duration(to: .now).components.seconds) s")
                }
            } else if stall.isArmed {
                Text("Waiting for the next check")
            }
            Button(stall.isArmed ? "Resume checks" : "Pause next checks") {
                if stall.isArmed { stall.resume() } else { stall.arm() }
            }
        } header: {
            Text("Debug · Health checks")
        } footer: {
            Text("Pause, then reopen Watered. Checks stay paused until you resume or quit. Resuming can write to Apple Health.")
        }
    }
}
#endif
