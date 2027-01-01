//
//  ProfileView.swift
//  Watered
//
//  Created by Frank Sedivy on 30/08/2026.
//

import SwiftUI
import SwiftData

// MARK: - Profile View

/// Presents display-unit preferences and a draft daily hydration goal.
///
/// The parent persists unit changes immediately and commits the final goal on dismissal.
struct ProfileView: View {
    
    /// The parent's applied unit, used to format volumes without changing their stored value.
    @Binding var displayUnit: LiquidUnit
    
    /// The parent's goal draft, committed only when the Profile sheet closes.
    @Binding var dailyHydrationGoal: HydrationGoal

    /// Closes Profile through the parent's existing goal-commit-on-dismiss boundary.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.usesDevelopmentHistory) private var usesDevelopmentHistory
    
    var entries: [DrinkEntry] = []
    var catalogueResult: Result<DrinkCatalogue, Error> = Result { try DrinkCatalogueLoader().load() }

    var analytics: any AnalyticsClient = NoOpAnalyticsClient()

    @Environment(HydrationReminderController.self) private var reminders: HydrationReminderController?
    @State private var watchPairing = WatchPairingObserver.shared
    @Environment(\.scenePhase) private var scenePhase

    /// Identifies the installed artifact, independently of the current checkout.
    private var installedVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        return "Version \(version) (build \(build))"
    }

    // MARK: - Health and Persistence

    /// Optional so standalone previews do not require a live HealthKit dependency.
    @Environment(HealthAuthorizationController.self)
    private var healthAuthorization: HealthAuthorizationController?

    @Environment(\.modelContext) private var modelContext
    @Environment(AppStores.self) private var appStores: AppStores?

    @Environment(HealthExportCoordinator.self)
    private var healthExport: HealthExportCoordinator?
    @State private var healthIssues = HealthIssueRecords()

    private func refreshHealthIssues() {
        guard let healthExport else { return }
        do {
            try healthIssues.refresh(in: ModelContext(appStores?.health ?? modelContext.container), owner: healthExport.client.queueOwner)
        } catch {
            wateredLog("Could not refresh Apple Health issue count.")
        }
    }

    #if DEBUG
    // MARK: - Developer Actions

    /// Requests history deletion; nil hides the control and a thrown error presents feedback.
    var onDeleteAllDrinks: (() throws -> Void)? = nil
    var needsHealthCleanupNoticeForReset: () -> HealthDeletionNotice = { .none }
    @State private var deletionNotice = HealthDeletionNotice.none
    /// Controls confirmation before deleting the entire drink history.
    @State private var isConfirmingDrinkReset = false
    
    /// Presents an error when the parent cannot complete the deletion.
    @State private var isShowingDrinkResetError = false
    
    #endif
    
    // MARK: - Goal Editing

    /// Formats the goal in the selected display unit without mutating the goal draft.
    private var formattedDailyHydrationGoal: String {
        VolumeFormatter().wholeNumberString(
            from: dailyHydrationGoal.volume,
            displayedAs: displayUnit
        )
    }

    /// Bridges the goal draft to the stepper while preserving its original storage unit.
    private var dailyHydrationGoalValue: Binding<Double> {
        Binding(
            get: {
                dailyHydrationGoal.amount.value
            },
            set: { newValue in
                    dailyHydrationGoal = HydrationGoal(
                        amount: DrinkAmount(
                            value: newValue,
                            unit: dailyHydrationGoal.amount.unit
                        )
                    )
            }
        )
    }
    
    // MARK: - Body

    var body: some View {
        NavigationStack {
            Form {
                #if DEBUG
                if usesDevelopmentHistory {
                    AppAnnouncementView(announcement: AppAnnouncement(
                        title: "iCloud Development",
                        message: "Local history was copied to the sync store. Your original database was kept.",
                        systemImage: "icloud"
                    ))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                #endif
                Section("Display units") {
                    Picker("Volume unit", selection: $displayUnit) {
                        ForEach(LiquidUnit.allCases) { liquidUnit in
                            Text(liquidUnit.rawValue)
                                .tag(liquidUnit)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("displayUnitPicker")
                    .accessibilityHint("Changes the volume unit used across Watered.")
                }
                Section("Hydration goal") {
                    Stepper(
                        value: dailyHydrationGoalValue,
                        in: 500...5000,
                        step: 100
                    ) {
                        Text("Daily goal: \(formattedDailyHydrationGoal)")
                            .accessibilityIdentifier("dailyHydrationGoalText")
                    }
                    .accessibilityIdentifier("dailyHydrationGoalStepper")
                    .accessibilityHint("Changes the daily hydration goal used by Today.")
                }
                if let reminders {
                    HydrationReminderSection(controller: reminders, analytics: analytics)
                }
                Section("Syncing") {
                    if watchPairing.isPaired {
                        NavigationLink("Apple Watch") {
                            WatchDrinkAvailabilityView(catalogueResult: catalogueResult)
                        }
                        .accessibilityIdentifier("appleWatchPreferencesLink")
                    }
                    if let healthAuthorization, let healthExport {
                        let count = healthIssues.unreadCount
                        NavigationLink {
                            HealthSyncView(authorization: healthAuthorization, coordinator: healthExport,
                                           analytics: analytics, entries: entries, displayUnit: displayUnit,
                                           issues: healthIssues)
                                .modelContainer(appStores?.health ?? modelContext.container)
                        } label: {
                            HStack {
                                Text("Apple Health")
                                Spacer()
                                HealthIssueBadge(count: count)
                            }
                        }
                        .accessibilityValue(count == 0 ? "" : (count == 1 ? "1 affected drink" : "\(count) affected drinks"))
                    }
                }

                #if DEBUG
                if reminders != nil || healthExport != nil || onDeleteAllDrinks != nil {
                    Section("Developer Tools") {
                        TodayRendererPicker()
                        if let reminders {
                            NavigationLink("Verify reminders") {
                                DebugReminderView(controller: reminders)
                            }
                        }
                        if let healthExport {
                            NavigationLink("Health recovery") {
                                DebugHealthRecoveryView(coordinator: healthExport)
                                    .modelContainer(appStores?.health ?? modelContext.container)
                            }
                            .accessibilityIdentifier("healthRecoveryLink")
                            NavigationLink("Verify HealthKit export") {
                                DebugHealthExportView(coordinator: healthExport)
                                    .modelContainer(appStores?.health ?? modelContext.container)
                            }
                        }
                        if let deleteAllDrinks = onDeleteAllDrinks {
                            Button("Delete all drinks", role: .destructive) {
                                deletionNotice = needsHealthCleanupNoticeForReset()
                                isConfirmingDrinkReset = true
                            }
                            .accessibilityIdentifier("deleteAllDrinksButton")
                            .confirmationDialog(
                                "Delete all drinks?",
                                isPresented: $isConfirmingDrinkReset,
                                titleVisibility: .visible
                            ) {
                                Button("Delete all drinks", role: .destructive) {
                                    do {
                                        try deleteAllDrinks()
                                        dismiss()
                                    } catch {
                                        wateredLog("Profile reset failed.")
                                        isShowingDrinkResetError = true
                                    }
                                }
                                .accessibilityIdentifier("confirmDeleteAllDrinksButton")
                        
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                if deletionNotice == .unavailable {
                                    Text("This removes all drinks from Watered. Watered couldn’t check sync status. Check Apple Health for any remaining samples. Your settings and goal history stay unchanged. This cannot be undone.")
                                } else if deletionNotice == .cleanup {
                                    Text("This removes all drinks from Watered. Apple Health cleanup may finish later if permission is unavailable. Your settings and goal history stay unchanged. This cannot be undone.")
                                } else {
                                    Text("This removes all drinks from Watered. Your settings and goal history stay unchanged. This cannot be undone.")
                                }
                            }
                            .alert(
                                "Could not delete drinks",
                                isPresented: $isShowingDrinkResetError
                            ) {
                                Button("OK", role: .cancel) {}
                            } message: {
                                Text("Your drink history could not be deleted.")
                            }
                        }
                    }
                }
                #endif

                Section {
                    EmptyView()
                } footer: {
                    Text(installedVersion)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profileAppVersion")
                }
            }
            .task { watchPairing.start() }
            .onAppear { refreshHealthIssues() }
            .onChange(of: healthExport?.progressRevision) { refreshHealthIssues() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    watchPairing.start()
                    refreshHealthIssues()
                }
            }
            .navigationTitle("Profile")
            .accessibilityIdentifier("profileScreen")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        dismiss()
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("profileDoneButton")
                }
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ProfileView(
        displayUnit: .constant(.milliliters),
        dailyHydrationGoal: .constant(
            HydrationGoal(
                amount: DrinkAmount(value: 2700, unit: .milliliters)
            )
        )
    )
}
