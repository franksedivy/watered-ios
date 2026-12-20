import SwiftData
import SwiftUI
import WatchKit

/// Native drink and amount pickers retain the draft when local persistence fails.
struct WatchQuickLogView: View {
    let container: ModelContainer
    let onSave: () -> Void
    private let catalogueResult: Result<DrinkCatalogue, Error>
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WatchQuickLog
    @State private var failedToSave = false

    init(container: ModelContainer, unit: LiquidUnit, enabledDrinkIDs: Set<String>, onSave: @escaping () -> Void) {
        catalogueResult = Result { try DrinkCatalogueLoader().load() }
        self.container = container
        self.onSave = onSave
        _draft = State(initialValue: WatchQuickLog(unit: unit, enabledDrinkIDs: enabledDrinkIDs))
    }

    var body: some View {
        NavigationStack {
            Form {
                if case .success(let catalogue) = catalogueResult {
                    let drinks = draft.availableDrinks(in: catalogue)
                    if drinks.count > 1 {
                        Picker("Drink", selection: $draft.selectedDrinkID) {
                            ForEach(drinks) { drink in
                                Text(drink.name).tag(drink.id)
                            }
                        }
                        .accessibilityIdentifier("watchDrinkPicker")
                    }
                }
                Picker("Amount", selection: $draft.selectedAmount) {
                    ForEach(draft.amounts, id: \.self) { amount in
                        Text(VolumeFormatter().string(
                            from: DrinkAmount(value: amount, unit: draft.unit).volume,
                            displayedAs: draft.unit)).tag(amount)
                    }
                }
                if failedToSave {
                    Text("Couldn’t save. Your drink and amount are kept. Try again.")
                        .font(.footnote)
                }
                Button(failedToSave ? "Try again" : "Add drink", action: save)
                    .disabled(draft.savedEntry != nil)
            }
            .navigationTitle("Add drink")
        }
    }

    private func save() {
        do {
            let store = WatchLocalStore(container: container)
            guard try draft.save(catalogue: { try catalogueResult.get() },
                                 persist: { try store.save($0) }) else { return }
            onSave()
            WKInterfaceDevice.current().play(.success)
            dismiss()
        } catch {
            failedToSave = true
            wateredLog("Watch drink could not be saved; draft retained.")
        }
    }
}
