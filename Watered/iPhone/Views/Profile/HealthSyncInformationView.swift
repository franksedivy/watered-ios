import SwiftUI

/// Optional explanations keep the primary screen focused on the person's sync choice.
/// Plain, scalable text provides a reading page without duplicating settings controls.
struct HealthSyncInformationView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                integrationHeader
                informationSection("About syncing") {
                    Text("Watered works without Apple Health. Each device shares only drinks logged on that device.")
                    Text("Enable sync and allow each type to share new eligible drink estimates. Allowing permission alone does not turn sync on.")
                }

                informationSection("What is shared") {
                    Text("Water is estimated water content, not drink volume or hydration credit. Caffeine is the saved estimate. Alcohol is an estimated number of 14 g standard drinks, based on volume and strength. Unknown or zero amounts are not sent.")
                    Text("Only drinks added while sync and the relevant permission are enabled are eligible, including newly added backdated drinks. Existing history and gaps are not filled in later.")
                }

                informationSection("Syncing issues") {
                    Text("For drinks logged on this iPhone, open Syncing issues here. For Watch drinks, open Apple Health in Watered on the Watch. Your drink stays saved in Watered.")
                    Text("Watered can still remove samples for deleted drinks when sync is off. If removal can’t be confirmed, check Apple Health.")
                }

                informationSection("Turning sync off and deleting drinks") {
                    Text("Turning sync off pauses pending uploads and leaves existing Health data in place. An upload already in progress may finish. Turning it back on resumes eligible pending work, without exporting missed history or older entries for newly allowed types.")
                    Text("The device that logged the drink checks for a matching Watered sample before removing it. If it’s offline, open Watered on that device after it reconnects.")
                }

                informationSection("If you lose or replace a device") {
                    Text("A new installation can’t finish pending syncs or removals, even after re-pairing a Watch. In Health on iPhone, open Water, Caffeine or Alcoholic Beverages and choose Show All Data. Check the time, amount and Watered source before deleting a sample manually.")
                }

                informationSection("Privacy") {
                    Text("Drink history can sync through iCloud. Watered keeps your sync choice, pending work and results on the device that logged the drink. Health data is handled by Apple according to your Health and iCloud settings.")
                    Text("Watered requests write access only for water, caffeine and alcoholic beverages. You can change each permission in Health at any time. Local drink logging remains available.")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Privacy & information")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Decorative pairing identifies the apps; the prose below explains one-way sharing.
    private var integrationHeader: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(spacing: 8) {
                Image("WateredInformationIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                Text("Watered")
                    .font(.caption)
            }
            Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(height: 72)
            VStack(spacing: 8) {
                Image("AppleHealthIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                Text("Apple Health")
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Watered and Apple Health")
    }

    /// Groups prose under a semantic heading while retaining Dynamic Type and reading order.
    private func informationSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .font(.body)
        .fixedSize(horizontal: false, vertical: true)
    }
}
