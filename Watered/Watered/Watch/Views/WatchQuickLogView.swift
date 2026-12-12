import SwiftData
import SwiftUI
import WatchKit

/// A native amount picker keeps the draft visible when local persistence fails.
struct WatchQuickLogView: View {
    let container: ModelContainer
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WatchQuickLog
    @State private var failedToSave = false

    init(container: ModelContainer, unit: LiquidUnit, onSave: @escaping () -> Void) {
        self.container = container
        self.onSave = onSave
        _draft = State(initialValue: WatchQuickLog(unit: unit))
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Amount", selection: $draft.selectedAmount) {
                    ForEach(draft.amounts, id: \.self) { amount in
                        Text(VolumeFormatter().string(
                            from: DrinkAmount(value: amount, unit: draft.unit).volume,
                            displayedAs: draft.unit)).tag(amount)
                    }
                }
                if failedToSave {
                    Text("Couldn’t save. Your amount is kept. Try again.")
                        .font(.footnote)
                }
                Button(failedToSave ? "Try again" : "Add water", action: save)
                    .disabled(draft.savedEntry != nil)
            }
            .navigationTitle("Still water")
        }
    }

    private func save() {
        do {
            let store = WatchLocalStore(container: container)
            guard try draft.save(catalogue: { try DrinkCatalogueLoader().load() },
                                 persist: { try store.save($0) }) else { return }
            onSave()
            WKInterfaceDevice.current().play(.success)
            dismiss()
        } catch {
            failedToSave = true
            wateredLog("Watch water could not be saved; draft retained.")
        }
    }
}
