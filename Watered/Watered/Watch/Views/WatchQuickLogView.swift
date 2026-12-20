import SwiftData
import SwiftUI
import WatchKit

/// Drink and Crown amount controls retain the draft when local persistence fails.
struct WatchQuickLogView: View {
    let container: ModelContainer
    @Environment(\.isLuminanceReduced) private var reducedLuminance
    @Environment(\.scenePhase) private var scenePhase
    private var dimmed: Bool { reducedLuminance || scenePhase != .active }
    let onSave: () -> Void
    private var catalogueResult: Result<DrinkCatalogue, Error> { Result { try DrinkCatalogueLoader().load() } }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable var draft: WatchQuickLog
    let liquidEffect: WatchLiquidEffect
    let numberSize: CGFloat
    @State private var failedToSave = false

    var body: some View {
        VStack(spacing: 4) {
            // if case .success(let catalogue) = catalogueResult {
            //     let drinks = draft.availableDrinks(in: catalogue)
            //     if drinks.count > 1 {
            //         Picker("Drink", selection: $draft.selectedDrinkID) {
            //             ForEach(drinks) { drink in
            //                 Text(drink.name).tag(drink.id)
            //             }
            //         }
            //         .pickerStyle(.navigationLink)
            //         .accessibilityIdentifier("watchDrinkPicker")
            //     }
            // }
            amountControl
            if failedToSave {
                Text("Couldn’t save. Your drink and amount are kept. Try again.")
                    .font(.footnote)
            }
            // Button(failedToSave ? "Try again" : "Add drink", action: save)
            //     .disabled(draft.savedEntry != nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var amountControl: some View {
        let amount = VolumeFormatter().string(
            from: DrinkAmount(value: draft.selectedAmount, unit: draft.unit).volume,
            displayedAs: draft.unit)
        return amountText(amount)
            .font(.system(size: numberSize, weight: .medium, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.35)
            .watchLiquidText(liquidEffect)
            .foregroundStyle(dimmed ? .white : .black)
            .padding(.horizontal, typeSize.isAccessibilitySize ? 12 : 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .contentShape(Rectangle())
            .accessibilityLabel("Amount")
            .accessibilityValue(amount)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: draft.amountIndex += 1
                case .decrement: draft.amountIndex -= 1
                @unknown default: break
                }
            }
    }

    private func amountText(_ amount: String) -> Text {
        let suffix = amount.suffix(2)
        guard draft.unit == .milliliters, suffix.lowercased() == "ml" else {
            return Text(amount)
        }
        let number = Text(amount.dropLast(suffix.count).trimmingCharacters(in: .whitespaces))
        let unit = Text(String(suffix))
            .font(.system(size: 24, weight: .medium, design: .rounded))
        return Text("\(number)\(unit)")
    }

    private func save() {
        do {
            let store = WatchLocalStore(container: container)
            guard try draft.save(catalogue: { try catalogueResult.get() },
                                 persist: { try store.save($0) }) else { return }
            onSave()
            WKInterfaceDevice.current().play(.success)
        } catch {
            failedToSave = true
            wateredLog("Watch drink could not be saved; draft retained.")
        }
    }
}
