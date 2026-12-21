import SwiftUI
import SwiftData

/// Browses catalogue availability independently of logged drinks and their captured facts.
struct WatchDrinkAvailabilityView: View {
    let catalogueResult: Result<DrinkCatalogue, Error>
    @Environment(\.modelContext) private var modelContext
    @Query private var preferences: [PersistentAppSettings]
    @State private var showsSaveError = false

    private var settings: PersistentAppSettings? {
        AppSettingsResolver.preferred(in: preferences)
    }

    var body: some View {
        Group {
            switch catalogueResult {
            case .success(let catalogue):
                Form {
                    Section {
                        ForEach(catalogue.orderedCategories) { category in
                            NavigationLink(category.name) {
                                categoryView(category, catalogue: catalogue)
                            }
                        }
                    } header: {
                        Text("Drink availability")
                    } footer: {
                        Text("Choose the drinks available on your Apple Watch. Changes sync through iCloud. Your Watch keeps its last selection while offline.")
                    }
                }
            case .failure:
                ContentUnavailableView("Drinks unavailable", systemImage: "exclamationmark.triangle", description: Text("Reopen Watered to try loading the drinks again."))
            }
        }
        .navigationTitle("Apple Watch")
    }

    /// Lists the active choices for one category using the stored Watch selection.
    ///
    /// - Parameters:
    ///   - category: Category selected on the previous screen.
    ///   - catalogue: Validated catalogue that supplied the category.
    private func categoryView(_ category: DrinkCategory, catalogue: DrinkCatalogue) -> some View {
        List {
            ForEach(catalogue.activeDrinks(inCategoryID: category.id)) { drink in
                let selected = (settings?.watchDrinkIDs ?? AppSettings.defaultWatchDrinkIDs).contains(drink.id)
                Button {
                    toggle(drink.id)
                } label: {
                    HStack {
                        Text(drink.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .disabled(drink.id == "still-water" || settings == nil)
                .accessibilityValue(selected ? "Selected" : "Not selected")
                .accessibilityHint(drink.id == "still-water" ? "Still water is always available." : "Changes availability on Apple Watch.")
                .accessibilityIdentifier("watchDrink-\(drink.id)")
            }
        }
        .navigationTitle(category.name)
        .alert("Could not save drink availability", isPresented: $showsSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your previous selection is unchanged. Please try again.")
        }
    }

    /// Updates the Watch selection only when preferences are available.
    ///
    /// - Parameter id: Stable catalogue identity to toggle. Still water cannot be removed.
    private func toggle(_ id: String) {
        guard id != "still-water", let settings else { return }
        var selection = settings.watchDrinkIDs
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        do {
            try AppSettingsPersistence.saveWatchDrinkIDs(selection, settings: settings, in: modelContext)
        } catch {
            showsSaveError = true
        }
    }
}
