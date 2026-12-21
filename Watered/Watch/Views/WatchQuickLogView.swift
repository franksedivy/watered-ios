import SwiftUI

/// Displays the current Crown amount and touch-only drink selection.
struct WatchQuickLogView: View {
    let catalogue: DrinkCatalogue?
    @Environment(\.isLuminanceReduced) private var reducedLuminance
    @Environment(\.scenePhase) private var scenePhase
    private var dimmed: Bool { reducedLuminance || scenePhase != .active }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable var draft: WatchQuickLog
    let liquidEffect: WatchLiquidEffect
    let numberSize: CGFloat
    @GestureState private var isDragging = false
    @State private var dragOffset: CGFloat = 0

    // MARK: - Body

    var body: some View {
        VStack(spacing: 4) {
            amountControl
            if let catalogue {
                let drinks = draft.availableDrinks(in: catalogue)
                if drinks.count > 1 {
                    drinkPicker(drinks)
                        .offset(y: -8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Drink Selection

    /// Touch-only paging leaves the Digital Crown with the amount control.
    ///
    /// - Parameter drinks: Enabled, active definitions in paging order. The caller hides the picker for a single choice.
    private func drinkPicker(_ drinks: [DrinkDefinition]) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width * 0.66
            let step = width + 8
            let index = drinks.firstIndex { $0.id == draft.selectedDrinkID } ?? 0
            let lower = max(0, index - 2)
            let upper = min(drinks.count - 1, index + 2)
            ZStack {
                ForEach(drinks[lower...upper]) { drink in
                    let position = drinks.firstIndex { $0.id == drink.id } ?? index
                    drinkPill(drink, width: width)
                        .offset(x: CGFloat(position - index) * step + dragOffset)
                }
            }
            .frame(width: geometry.size.width, height: 44)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8)
                    .updating($isDragging) { _, active, _ in active = true }
                    .onChanged { value in
                        let left = -CGFloat(drinks.count - 1 - index) * step
                        let right = CGFloat(index) * step
                        dragOffset = min(max(value.translation.width, left), right)
                    }
                    .onEnded { value in
                        let travel = value.predictedEndTranslation.width
                        let direction = abs(travel) > step * 0.3 ? (travel < 0 ? 1 : -1) : 0
                        let next = min(max(index + direction, 0), drinks.count - 1)
                        snap(to: drinks[next])
                    }
            )
            .onChange(of: isDragging) { _, active in
                // A cancelled gesture can reset without delivering onEnded.
                if !active && dragOffset != 0 { snap(to: drinks[index]) }
            }
            // Reset the horizontal selection instantly while the parent slides the whole draft in.
            .animation(nil, value: ObjectIdentifier(draft))
            .accessibilityIdentifier("watchDrinkPicker")
        }
        .frame(height: 44)
    }

    private func snap(to drink: DrinkDefinition) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            dragOffset = 0
            draft.selectedDrinkID = drink.id
        }
    }

    private func drinkPill(_ drink: DrinkDefinition, width: CGFloat) -> some View {
        let selected = draft.selectedDrinkID == drink.id
        return Button {
            snap(to: drink)
        } label: {
            Text(drink.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 8)
                .frame(width: width, height: 36)
                .foregroundStyle(selected ? Color.black : Color.white)
                .background {
                    let tint = selected ? Color.white : Color.black
                    if reduceTransparency || contrast == .increased {
                        Capsule().fill(tint)
                    } else {
                        Color.clear.glassEffect(
                            .regular.tint(tint.opacity(selected ? 0.6 : 0.4)),
                            in: Capsule())
                    }
                }
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("watchDrink-\(drink.id)")
    }

    // MARK: - Amount Readout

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
}
