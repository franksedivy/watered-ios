# Architecture

For 0.8, follow the history commit through [signed stall checks](TESTING.md#signed-health-stall-checks-345). This implementation map does not establish distribution or release readiness.

## Structure

Paths below are relative to `Watered/`. The project navigator mirrors the source folders.

- `iPhone/` and `Watch/` contain the app entry points, platform views and configuration files.
- `Widgets/iPhone/` and `Widgets/Watch/` contain the extension entry points and configuration.
- `Shared/` holds common models, catalogue files, storage records, utilities and widget summary code. Each file has one navigator entry. Target Membership selects which products compile or bundle it. For example, both apps bundle `Shared/Resources/DrinkCatalogue` as a folder, while only the extensions bundle `Shared/Resources/WidgetAssets.xcassets`.
- `Tests/` groups the existing test folders. Watch logic tests run in the hosted iPhone unit target. The iPhone app also compiles selected Watch support files to make them available to those tests.

All five source and test folders are synchronised with disk. When adding a file, check **Target Membership** in Xcode’s File inspector.

| Folder | Default membership and exceptions |
| --- | --- |
| `iPhone/` | Watered. Owns the iPhone Health preference, export jobs and worker. |
| `Watch/` | WateredWatch. Owns the Watch Health preference, export jobs and worker. Include individual files in the iPhone app or Watch complication only when needed. |
| `Shared/` | Both apps. Select each widget that needs the file and deselect any app that does not. |
| `Widgets/` | Select the appropriate extension for new source files. Each extension uses its own Info.plist through build settings. |
| `Tests/` | WateredTests. For new UI tests, deselect WateredTests and select WateredUITests. |

| Area | Responsibility and entry points |
| --- | --- |
| App | `iPhone/App/WateredApp.swift` loads the catalogue, chooses analytics and configures SwiftData. `AppLaunchConfiguration` selects isolated Debug test storage. |
| App shell | `iPhone/Views/WateredRootView.swift` forwards dependencies. `iPhone/Views/WateredTabView.swift` coordinates navigation, sheets, persistence integration and applied settings. |
| Domain | `Shared/Models/` contains drink amounts, catalogue identities, immutable logged snapshots, goals and calculation inputs/results. |
| Catalogue | `Shared/Catalogue/` loads and validates bundled definitions, resolves preparations and calculates estimates for new entries. |
| Persistence | `Shared/Persistence/` defines history records and preference resolution. `iPhone/Persistence/` owns phone writes and recovery. `Watch/Persistence/` reads the replica and saves offline. |
| Shared state | `iPhone/Store/WateredStore.swift` holds loaded drink history, filters by calendar day and derives supported recent shortcuts. |
| Presentation | `HydrationTracker` calculates summaries; `iPhone/ViewData/HydrationSummaryViewData.swift` formats them; SwiftUI views present them. |
| Analytics | Debug logs locally; Release uses `NoOpAnalyticsClient`. Neither current implementation sends network events. |

## Logging and reading drinks

A new selection is resolved against the current validated catalogue. `DrinkCatalogueSnapshot` captures identity, name, preparation, resolved estimates and catalogue/calculation versions. `DrinkEntry` requires this snapshot.

`DrinkSubmissionHandler` invokes persistence first. Only after saving succeeds does it update `WateredStore` and record a success event. Replicas use `SharedHistoryWrites`. Both app hosts share `HealthExportCoordinator.saveDrink`, which only consults in-memory eligibility and saves history before scheduling local Health work.

Saved entries are restored from captured facts rather than recalculated using current definitions. Catalogue failure must not prevent history access. Removed or retired drinks remain readable from valid snapshots. Old enum-only development records are not automatically migrated or assigned invented estimates; see [Development Drink Data](Development-Drink-Data.md).

Recents include only current, supported definitions and preparations, deduplicated by identity, amount, unit and preparation. Repeating one resolves fresh estimates and creates a new entry. It does not copy the old snapshot as a new log.

## Hydration and units

`HydrationTracker` uses the entries supplied by its caller; calendar-day filtering is outside the tracker. Consumed volume and estimated hydration are different totals. Unknown hydration propagates as `nil`; zero and negative values remain meaningful. Breakdown grouping uses stable catalogue IDs and a deterministic latest name.

`HydrationSnapshot` is a derived summary, distinct from the immutable `DrinkCatalogueSnapshot` saved with a drink. View data formats the summary and applies display clamping without rewriting saved estimates. Volume conversion and formatting live in `Utilities/`.
`Shared/ViewData/AddDrinkVolumeSelection.swift` retains an exact amount and source unit while
preparing the Add Drink wheel in the applied Profile unit. Converted non-preset
values are included without snapping; only a changed wheel selection replaces the
amount. Session drafts and submission retain the captured value/unit rather than
rounded display text. Recent labels use the same volume formatter with the applied
unit; shortcut identity and repetition retain the original amount and preparation.

## Widget summary boundary (#189)

The app owns SwiftData and Health export. `AppStores` keeps both active databases in
the app sandbox even with the widget App Group configured. `PrimaryStoreConfiguration`
retains the original combined-store definition for copying and tests. Store-open
failure never resets the databases.

`StorageModelOwnership` classifies drinks, settings and goal history as shared-data
candidates, and Health consent/export records as device-local. `AppStores` uses these
lists for separate containers with CloudKit disabled; the legacy primary schema still
combines them for the one-time copy and tests. `StorageModelOwnershipTests` guards
the model membership, existing configuration location and explicit cloud opt-out.

`WidgetPublicationCoordinator` reads committed settings and restorable drinks
in a fresh context, then derives the same daily totals as Today. Successful
drink, deletion and settings actions trigger publication. Launch, foreground
and calendar changes reconcile the cache. Import refreshes also republish. The daily query includes deletion markers so copies count once and a marked UUID contributes nothing. A cache failure leaves the saved
action and its analytics intact.

### Cache and refresh

The App Group holds a regenerable JSON summary with canonical millilitres,
saved units and local-day metadata. It contains daily totals and the goal.
Drink history and Health records stay in their existing stores. The extension
reads at most 64 KiB plus one byte to detect oversized files.

The app writer stages and atomically replaces the cache with after-first-unlock
protection. It checks the directory, staged file and final file. A failed final
check can leave matching bytes, so the coordinator retries publication before
requesting a reload. A later successful publication coalesces reload requests
across the three widget families. WidgetKit decides when to refresh.
[Device verification](https://github.com/franksedivy/watered-ios/issues/193)
records physical protection and signing evidence.

A valid older summary can supply the saved goal and units for an empty new day
in the same calendar and time zone. The app reads the actual cache day so it
can publish committed current-day data. Missing, invalid or inaccessible data
uses the water-drop fallback. Gallery snapshots use synthetic data. WidgetKit
controls redaction of privacy-sensitive values.

### Navigation

Widget taps open Today. The medium Add Drink link opens or resumes the form.
A resumed draft keeps its original source. A fresh widget draft records
`widget` after a successful save. Profile dismisses and commits its goal
before presenting a pending Add Drink route.

See [the Widgets wiki page](https://github.com/franksedivy/watered-ios/wiki/Widgets)
for supported layouts and [Testing](TESTING.md#widget-publication-and-timelines-191)
for coverage and device checks.

## Separate local stores (#175)

`AppStores` opens `WateredStores-v1/history.store` and `health.store` beside the
original sandbox database. History contains drinks, settings and goal history;
Health contains device-local consent, frozen jobs, retries and acknowledgements.
Both schemas/configurations explicitly disable CloudKit. The widget still reads its
local JSON cache, published from committed history/settings; App Groups do not move
the primary stores or provide cross-device sharing.

On first opening, all five original record kinds are copied field-for-field into
an unpublished sibling directory. Incomplete/hidden snapshots, duplicates, timestamps
and Health state are preserved without domain remapping or backfill. Both stores
commit and their row counts are checked before the directory is published with one
move. The original database is retained and no longer used for app writes. A failed
copy discards only its unpublished staging directory and can retry from the original.
A crash can leave an unused staging directory; it never becomes the active database.
Published stores are never recopied or silently reset, including when opening fails.
This is a one-time local copy, not a bidirectional migration or downgrade mechanism.

`WateredApp` installs history as the default model container and attaches the worker
to both stores before views activate it. Health settings, status, cleanup and Debug
export views receive the Health container. Explicit Debug recovery reads local
acknowledgements alongside the separate history container. Isolated launch fixtures
are seeded in memory and copied into the same split shape; personal stores are not
opened by those fixtures.

Each device uses its last completed permission snapshot at creation. Unknown grants stay ineligible even if a later check succeeds. Activation and permission refresh share outstanding checks so navigation and repeated saves can continue during a stalled lookup.

Drink saves commit history first. A background context then stores eligible work.
Recovery still activates blocked jobs from earlier builds. Deletion
commits a history marker first, prepares local cleanup second, then removes hidden
history only from authoritative local stores. If a Health request is active, the coordinator only hides history, waits for
the callback, and queues cleanup using fresh history reads. Recovery runs before I/O
and between passes. Jobs survive history removal; repeated recovery preserves retries
and acknowledgements. UI state, widgets and success analytics follow durable history.

Only authoritative local history permits cleanup based on absence. Cloud replicas retain markers even after Health cleanup. A launch that sees either cloud directory also uses the conservative replica policy, even when reading an older local store. Fixed Debug-only
`wateredLog` messages contain no record identities, payloads or raw errors.

### Watch history and local writes

`SharedHistorySchema` supplies the three history models to both apps without a
Health dependency. On device, `WateredWatchApp` opens the private replica for
the build environment. The simulator opens an empty in-memory history with local settings.
An opening error shows an unavailable state and leaves existing data intact.
Storage tests can supply an isolated local URL to `WatchLocalStore`.

Stats displays the saved `DrinkEntrySource` as **iPhone**, **Apple Watch** or
**Manual** for earlier entries with no device information. Repeating a drink on
iPhone creates a new iPhone entry. The source travels with history and never
authorises Health work. All three sources represent user-entered samples.
Update both apps before testing. Older builds recognise only `manual` and
omit newer source values when reading history.

Watch Quick Log passes its resolved snapshot to `WatchHealthSession.save`.
The shared transaction rejects duplicate IDs and rolls back failed insertions.
If the Health store could not open, `WatchLocalStore` commits history alone.
Recovery never creates work for that drink. A failed shared transaction leaves the
draft available for retry without attempting a second history-only insertion.
The complication reads a separate Watch-local summary cache.

### CloudKit history (#176)

On physical devices, Release opens a separate Production history replica. The
first copy starts from local history, never from the Development replica. Both
environments reuse device-local Health state. Release iPhone simulators stay local.
The Watch simulator uses in-memory history. Neither establishes delivery.

The iPhone Debug app can open the shared history schema in the existing private
Development container. `-enableDevelopmentCloudHistory` copies committed local
history once into a separate store before opening it for sync. The original
database and device-local Health store are retained. The app reopens the
published Development store on later Debug launches. Device procedures are in
[Testing](TESTING.md#migrate-a-pre-release-install-to-development-icloud-226).
[Earlier fixture evidence](review/176/development-cloudkit-evidence.md) remains
available for reference.

## Daily hydration reminders (#257, #258, #259)

The iPhone [scheduler](../Watered/iPhone/Reminders/HydrationReminderScheduler.swift) uses three stable request IDs and repeating local calendar times (08:00, 13:00 and 20:00). Goal progress has no effect. Cancellation and failed scheduling remove only those pending IDs, including any earlier schedule.

The app-owned [controller](../Watered/iPhone/Reminders/HydrationReminderController.swift) stores opt-in in iPhone UserDefaults (off by default), outside synced settings. Only an explicit enable can prompt. Launch and foreground refreshes silently reapply the latest intent, serialising changes with any ongoing scheduling. Isolated launches skip the live controller. Drink logging never waits for reminders.

Permission denial, revocation or scheduling failure leaves opt-in intact. The [Profile section](../Watered/iPhone/Views/Profile/HydrationReminderSection.swift) shows the requested switch value immediately, then switches off on failure and offers Notification Settings or retry. Silent foreground checks keep the previous state visible until they finish. [Simulator captures](review/259/README.md) show the three main states. The controller reports `status == .active`, which means iOS authorised notifications and accepted all three requests. Delivery still depends on system settings and Focus.

Profile reports the property-free `daily_reminders_enabled` event once when an explicit enable or retry activates the routine. Automatic restoration, denial, failure and cancellation emit no analytics. Debug logs user requests and changed outcomes locally through `wateredLog`. Release discards both analytics and diagnostics.

[Controller tests](../Watered/Tests/WateredTests/HydrationReminderControllerTests.swift) cover permission, restoration and overlapping changes. [Scheduler tests](../Watered/Tests/WateredTests/HydrationReminderSchedulerTests.swift) check request content, calendar matching across clock and zone changes, replacement and cleanup. Actual delivery requires device verification (#260).

## Settings and goal history

SwiftData stores drink entries, app settings and goal-change records. `PersistentAppSettings` declares schema defaults for all required fields; its explicit initializer still captures locale-aware first-run settings and supplied preferences. Existing rows retain their saved values through automatic store opening; no custom migration or reset is introduced by this defaults change. `AppSettingsPersistence.loadOrCreate` creates first-run settings and a baseline goal record together. Profile edits use a draft; dismissal saves the final changed goal once. Unchanged goals create no additional record. A failed goal save preserves the applied goal.

`AppSettingsResolver` selects the same whole record for app loading and widget
publication. Valid explicit/legacy preferences outrank untouched first-run defaults;
then the latest `updatedAt` wins, with deterministic stored-value tie-breakers.
`hasUserEdits` defaults to true for legacy rows, is false only for new first-run
records, and becomes true in the same transaction as a changed goal or display unit.
Failed saves roll it back. Duplicate rows are retained; resolution does not rewrite
history or merge goal amount/unit across records. App settings reload on foreground.
This is duplicate selection, not a guarantee about CloudKit field-level merging or
live remote-change delivery; those remain sync-integration work.

Display-unit persistence is separate from goal changes. Failed saves preserve the applied
unit used by fresh/restored Add Drink forms and the recent menu. Settings `updatedAt` is not the timestamp of a specific goal change. Retaining goal history does not by itself prove that every historical screen applies historical goals.

## Catalogue and current UI boundary

`iPhone/ViewData/AddDrinkPreparationPresentation.swift` owns persistent preparation rows
and their category sheet heights. Coffee retains caffeine and shots rows; Tea and
Soft Drinks retain one caffeine row. Alcohol retains its Non-alcoholic row and
ABV controls, with the toggle disabled where the catalogue offers no alternative.
Catalogue capabilities determine availability
and the supported alternative. Disabled rows are presentation placeholders, not
new preparations or changes to caffeine estimates. The view retains selection,
draft and submission responsibilities.

`iPhone/ViewData/AddDrinkArtworkSize.swift` owns Add Drink's local artwork presentation
hints and small/medium/large bounds (54/64/74 pt). Espresso selects small and
Sparkling wine medium; absent hints resolve to large. The row retains its fixed
88 × 88 pt cell. These hints do not enter catalogue definitions, preparations or
saved snapshots, so catalogue schema/content/manifest versions are unchanged.

The manifest names category JSON resources explicitly; the loader validates the assembled catalogue and fails rather than returning a partial result. See [Drink Catalogue Files](Drink-Catalogue-Files.md) for formats and content maintenance. The catalogue contains 60 definitions: four Water, seven Coffee, ten Tea, four Juices, six Soft Drinks, three Wellness, four Sports & Energy, twelve Milk & Alternatives, eight Alcohol and two Other, under content development-25 / schema 6. Alcohol uses discrete ABV choices and optional non-alcoholic preparations; calculation version 3 gives alcoholic preparations zero goal credit. Optional saved preparation/ABV fields preserve older rows without recalculating history. The four Water, seven Coffee, ten Tea, four Juice, six Soft Drink, three Wellness, four Sports & Energy and twelve Milk & Alternatives definitions have reviewed water-content fractions; the eight Alcohol definitions use reviewed strength tables and both Other definitions have reviewed fixed fractions. Coffee water fractions remain fixed across regular/decaf and shot counts. Calculation version 5 captures a separate optional water amount in snapshots and persistence; existing rows remain unknown. HealthKit mapping remains separate.

The merged #104 interaction work provides bundled drink artwork, category defaults, preparation controls, a long-press recent menu and a session-only unsaved draft owned by the app shell. See [Add Drink interaction](Add-Drink-Category-Prototype.md). Persistent last-used category choices remain unfinished.

## Maintaining this map

Update this document when responsibilities or data contracts change. Record significant rationale separately using a [decision record](decisions/TEMPLATE.md), linking any relevant historical entry in the wiki Decision Log. Do not turn this file into a release backlog.

Alcohol water uses schema 6 reviewed tables for every supported ABV and a separate
non-alcoholic fraction where offered. Calculation version 5 resolves the selected
preparation before saving water; no historical amounts are recalculated.


`Shared/HealthExport/AlcoholExportQuantity.swift` is the pure saved-volume/ABV conversion
for the approved 14 g standard-drink convention (`alcohol-14g-v1`). It returns
positive, known-zero, unknown or invalid results without catalogue lookup, HealthKit
calls or changes to saved entries. Sample dates, permissions and durable export
policy/version context remain integration responsibilities. See the mapping decision.

## HealthKit authorization boundary

Both apps compile the client and permission controller in `Shared/HealthKit/` and
the mapping and deletion identity in `Shared/HealthExport/`. Each device exports only
its own eligible new drinks. The [Watch Debug check](TESTING.md#watch-healthkit-check-288)
uses synthetic samples and a separate local file for cleanup identities. It never
queues a drink or processes imported history.

**Device ownership under [#264](https://github.com/franksedivy/watered-ios/issues/264).**
The two sync paths
operate independently. Importing a drink through iCloud never creates a Health job.

```mermaid
flowchart TB
    subgraph Phone["iPhone"]
        P[Log drink] --> PH[Drink history]
        P -->|Eligible types| PJ[Local export jobs]
        PJ --> PK[iPhone HealthKit]
    end
    subgraph Watch["Apple Watch"]
        W[Log drink] --> WH[Drink history]
        W -->|Eligible types| WJ[Watch-local Health store]
        WH -->|History evidence| WW[Watch worker]
        WW <--> WJ
        WW --> WK[Watch HealthKit]
    end
    PH <--> C[(Watered iCloud history)]
    WH <--> C
    PK <--> H[Apple Health sync]
    WK <--> H
```

For example, deleting a Watch drink on iPhone will send a deletion marker through
iCloud. When the Watch receives it, the Watch will cancel pending work or request
cleanup of its own samples. Cleanup can therefore lag behind the visible deletion.

### Health queue ownership (#293)

The local switch and each new job carry an installation UUID. It never enters
shared history, HealthKit metadata or logs. A backup-excluded file selects
a [device-only Keychain item](https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly).
The worker loads it off the main actor. A missing installation marker or a new
device creates a different identity. An inaccessible Keychain leaves ownership
unknown and the worker retries later. Logging during that gap creates no job.

Restoring drink history does not create jobs. A copied queue cannot supply its
own authority. An unmatched preference appears off and unmatched jobs cannot
upload or delete, even after enabling sync. Unbound pre-release records receive
no special migration or prompt. Re-pairing can resume pending work only if the
same installation retains both its identity and local store. After replacement
or owner loss, check Health on iPhone for the Watered source, quantity and
original time before manually removing a sample. Another device never takes over.

### Agreed cleanup fallback for #264

The [#288 Debug checks](https://github.com/franksedivy/watered-ios/issues/288)
established feasibility. Both apps compile the same local Health models, worker,
status projection and split-store recovery helpers. #289 adds the cleanup states
and iPhone review controls. #291 attaches the Watch worker. Quick Log and
consent controls use that worker in #292. Both apps use verified-source cleanup from #293.

On a physical Watch, a sample carried the companion app's bundle ID while
`HKSource.default()` identified the Watch app. The default source filter found
nothing. Looking up the exact type and sync ID found the sample. Deletion using
its verified source and sync ID removed just that sample. Validate ownership
against the app and configured companion, and reject mismatched or multiple
results. Never delete by time, quantity or display name alone.

```mermaid
flowchart TD
    A[Save deletion and hide drink] --> B{Possible Health write?}
    B -->|No| C[Cancel unsent work]
    B -->|Yes| O{Local owner matches?}
    O -->|No or unknown| P[No automatic Health action]
    O -->|Yes| D[Query type and sync ID]
    D -->|One verified match| E[Delete by type, actual source, sync ID and UUID]
    E -->|One removed| F[Record local removal]
    D -->|Outside query window or unsafe match| G[Removal unconfirmed]
    D -->|No visible match| H[Bounded recheck]
    E -->|Zero removed| H
    H -->|Still unresolved| G
    H -->|Retry available| D
    G -->|Explicit retry after zero matches| D
    G -->|Dismiss| I[Hide notice locally]
```

After committing the deletion, let logging continue. Retry temporary failures
with backoff and pause on revoked access until permission returns. Cleanup
continues with uploads disabled. For possible writes, retain the minimum local
identity, original time, quantity, unit and retry state across restarts. Stop
automatic attempts once removal is unconfirmed. Never hand off another device's
jobs or request broader Health access.

Show unresolved deletions in **Syncing issues** with the type, quantity and original date and time.
The local job keeps the original drink name and volume when available before purge.
Older jobs without those details show the Health quantity only. **Dismiss**
hides the notice locally without confirming or retrying removal. If the
owner is permanently lost, provide general manual removal guidance where
possible. Another device cannot reconstruct its queue from synced history.

`WateredApp` retains `HealthAuthorizationController` and one injected `HealthKitClient`.
`AppleHealthKitClient` owns a long-lived system store, checks availability before access,
and requests only water, caffeine and alcohol write permissions with an empty read set.
The controller refreshes per-type status on foreground entry without prompting.
Creation uses the latest completed snapshot. Uploads recheck current authorization.
Only `requestAuthorizationFromUserAction()` may request permission. Profile’s Apple Health
screen invokes it through Review permissions in Debug and Release and displays per-type states/errors.
Its independent sync switch persists the app preference through the existing coordinator. The screen-opened and review-tapped
analytics events carry no properties; Debug logs locally and Release discards them.
Profile also supplies analytics to the coordinator's preference action: a committed
off-to-on transition emits `apple_health_sync_enabled`, with no properties. Failed
saves, already-on requests, disabling and operational/harness calls do not emit it.
Completion refreshes grants rather than assuming them.
Denied/revoked and not-determined states are per type; restricted/unavailable request
errors are separate from grants because the platform does not expose a distinct
per-type restricted authorization status. Errors retain no raw Health data or descriptions.

Permission grants do not enable sync. The #109 setting, eligibility
transaction, upload executor and deletion cleanup are described below.
Local saving remains independent. Isolated tests and app previews use
`FakeHealthKitClient`; standalone view previews do not construct a Health store.

## Frozen HealthKit sample mapping (#108)

`Shared/HealthExport/HealthSampleMapping.swift` maps saved water ml, caffeine mg and the
reviewed fractional alcohol count independently. The caller must supply the types
eligible at entry creation; the mapper never consults authorization or infers consent
from timestamps. Unknown, known zero, ineligible and invalid outcomes are distinct.
Invalid dates/consumed volume reject eligible types; individual quantity failures
leave other types available. Hydration credit and the current catalogue are unused.

`HealthSampleSpecification` freezes quantities, units, loggedAt, manual provenance,
catalogue/calculation context, export policy `health-export-v1`, alcohol policy where
applicable, and a namespaced entry-UUID/type identity with sync version 1. Its Codable
representation is persisted by #109's pending-work storage.
Retries must reuse that payload instead of mapping again. Policy versions are separate
from HealthKit sync version, which must not increase on retry.

`Shared/HealthKit/HealthSampleFactory.swift` validates the frozen specification and constructs
an HKQuantitySample with equal loggedAt start/end dates, the reviewed units, manual
metadata and sync identity/version. It rejects unsupported policies rather than
reinterpreting them. It does not open a Health store or perform writes. #109 owns
export persistence, execution and retries. Actual same-version
write behavior still needs controlled-device verification under #112.

## Durable Health export (#109)

`PersistentHealthSyncPreference` is device-local and defaults to disabled. Its
`enabledAt` records the latest enablement; it is not a history/backfill query.
On iPhone and Watch, activation and permission review refresh the latest known write
grants in memory. An explicit prompt clears the old grants. The app starts with no
known grants and never asks HealthKit for them during Add Drink, Recents or Quick Log.
External changes can remain unknown until a refresh. The worker checks access again
before upload and HealthKit enforces write permission.

At creation, freeze the device's committed opt-in, matching installation and latest
known grants with the drink's original facts. Disabled, denied, unavailable or unknown
types stay local. Neither later grants nor imports can create jobs. After the local
commit, a separate context queues only those frozen types. A crash or storage failure
before that queue commit can leave a local-only drink. Never scan history to fill the gap.
Once queued, retries use the stored payload and identity. Retain recovery for blocked
jobs from earlier builds. Revisit this policy before adding Health reads or import.

```mermaid
sequenceDiagram
    participant App as iPhone or Watch
    participant History as Drink history
    participant Jobs as Device-local queue
    participant HK as HealthKit
    App->>App: Freeze known grants and local opt-in
    App->>History: Save drink
    alt History commits
        History-->>App: Confirm local success
        opt Eligible types
            App-)Jobs: Queue original facts and eligible types
            Jobs->>HK: Check access and write sample
            HK-->>Jobs: Return result
            Jobs->>Jobs: Record outcome per type
        end
    else History rolls back
        Note over App: Keep draft for retry without creating jobs
    end
```

`PersistentHealthExport` stores a frozen Codable specification, stable per-type
identity, policy/sync versions, desired operation, status, attempt count, retry date,
sanitized failure and possible-write flag. The app adds these entities and optional
`PersistentDrinkEntry.deletedAt` without resetting storage. Only history syncs through CloudKit.
These leases, acknowledgements and preferences must not become cross-device state.

One app-lifetime `HealthExportCoordinator` serializes attempts. HealthKit permission
and Watch visibility checks, sample writes and verified deletion run off the main
actor. After an access check the worker reloads the job and history in fresh contexts,
checks ownership and honours any deletion or change of sync preference. Cleanup
remains eligible while uploads are disabled. The worker commits the in-flight
identity before submission and checks the attempt again before acknowledging it.
A new save can wake the worker without cancelling an already running retry.
Uncertain in-flight work retries its
original payload, identity and sync version 1. Acknowledged work is never resent or
queried for existence, including after manual deletion in Health.

Temporary failures retry with equal jitter: 15–30 seconds initially, doubling to
an upper limit of six hours. Due work runs while foreground execution is available,
on reopening/foregrounding, after a committed submission or enablement, and through
`retryNow()`. Permission-blocked work waits for a later trigger and restored grants;
invalid work stops. No retry requests permissions. Disabling prevents new upload
starts while allowing an in-flight result to persist. Local save/state/analytics
success does not await Health. Raw Health errors and payloads are not logged.

Deletion hides history before local cleanup. Recovery cancels never-started work and queues cleanup for possible writes. The serialized
worker settles late uploads before cleanup, including when exports are disabled.
`HealthDeletionTarget` carries the stable identity and frozen sample. The
production adapter runs the HealthKit lookup and deletion off the main actor.
It requests no additional permissions. A type and sync ID query returns at most
two matches. Exactly one must belong to Watered or its configured companion.
The worker verifies type, sync ID and version, quantity and both timestamps.
It pins the returned source and sample UUID in the deletion predicate, alongside
the type and sync ID. Missing facts or ambiguous results stop automatic cleanup.
One deletion confirms removal. With zero results the worker retries with backoff
until the persisted cleanup attempt count reaches three, including interrupted
requests. Temporary failures still use ordinary backoff. On Watch the worker
checks the frozen sample time against HealthKit’s current earliest permitted
date before upload or deletion. A pending upload older than that date stops
with `outsideQueryWindow` so it cannot create a sample beyond the local
cleanup window. A sample exactly at the boundary remains eligible.
An unavailable timestamp or an expired window stops
automatic Watch cleanup. See the [agreed fallback](#agreed-cleanup-fallback-for-264).

The existing local status field preserves earlier `succeeded` acknowledgements.
`removalUnconfirmed` waits for an individual decision even during a general retry.
An explicit retry preserves the attempt count. Legacy `userResolved` allows retirement
without reporting HealthKit success. Neither outcome changes history or consent.
The local preference has two optional fields for the last sync time and result.
Each write or removal result commits with its job acknowledgement. A failed
request keeps the whole processing pass unsuccessful. Idle checks, permission
checks and manual dismissal leave the timestamp alone. Existing stores start
without a timestamp. The iPhone footer shows only the date and time of the
last local request result, including failures. It does not confirm delivery to another device.

Each type persists its own deletion acknowledgement. The split-store worker can retire completed local jobs independently of the history marker. The legacy combined-store path uses `purgeCompletedDeletions` to remove both together. Profile → Apple Health → **Syncing issues** appears for upload problems, skipped exports or failed, blocked or unconfirmed removals. The Apple Health and Syncing issues badges count distinct drinks with unread issues.
After a visit the Profile badge clears and Syncing issues shows the unresolved drink count in grey. New issues restore the red unread count on both rows.
Opening Syncing issues marks the displayed entry/type operations as seen in the local
Health store. **Review permissions** uses the existing permission flow. **Try again**
bypasses backoff for the selected drink. Repeated temporary failures offer **Dismiss**
alongside retry. Dismissal hides only the displayed problems from this device’s
badges, list and Stats. It leaves the worker, permission, retry deadlines and
acknowledgements unchanged. A new permission problem, different quantity or later
removal can flag the same drink again. Exhausting automatic removal attempts also
creates a fresh warning, even if the temporary failure was dismissed.

Both apps start loading installation identity asynchronously when the real Health
client is created. If identity is still unavailable, logging commits history without
creating an upload. With a previously enabled, installation-bound preference, Watered
then tries to save a local notice without a sample. Only the matching installation can
display it once identity resolves. Dismissing it removes the notice. Later permission
or identity changes cannot trigger a backfill.

Stats marks affected drinks with `heart.slash.fill`. Detail shows the affected types or
a drink-level explanation for skipped exports. Deletion confirmations check selected
records owned by this installation, including queued uploads that may finish during
confirmation. If the lookup fails, the confirmation asks the user to check Apple Health.
Actual history deletion errors still surface separately.

`HealthSyncView` shows the persisted switch and final Privacy & information row
while disabled. Enabling reveals per-type permissions and, in Debug only, an Export status link. `HealthExportStatusView` owns the
per-type summaries and Retry now on that subpage. The main view’s bottom
Privacy & information row always opens `HealthSyncInformationView`, which presents explanatory/privacy prose without duplicate controls.
Cleanup issues stay actionable in **Syncing issues** even while uploads are off. Permission labels
retain their text and accessibility values alongside green Allowed and amber Not allowed.
Fresh contexts refresh the preference and value summaries after worker activity and
foreground entry; failed reads disable preference edits, and failed writes preserve
the previous choice. `HealthExportStatus` excludes deletion records from upload counts
and never infers current Health contents from acknowledged writes. Permission recovery
remains an explicit action, separate from enablement and retries. New stores remain disabled.
See [HealthKit privacy review](HealthKit-Privacy.md) for user-facing and store wording.

Same-version HealthKit deduplication requires #112's controlled-device evidence;
fake/simulator tests establish the local protocol only. The accepted limitation
remains: if a successful write is unacknowledged and the user removes it in Health,
recovery may recreate it. No exactly-once or background-completion guarantee.

### Debug verification harness

`iPhone/Debug/DebugHealthExportHarness.swift` provides in-memory, one-shot failure-before-I/O
and success-before-acknowledgement pause hooks for both uploads and cleanup. `DebugHealthExportView` exposes the
normal persisted switch, Retry now and local record inspection in Profile. It never
requeues acknowledged samples, mutates frozen payloads, reads Health history or emits
analytics. The hook calls and both Debug types are excluded from Release compilation.
The persisted export preference retains its ordinary cross-launch behavior; disable
it when device testing finishes. See [Testing](TESTING.md#debug-only-device-harness-109-112).

### Isolated Health UI fixtures (#111)

`DebugHealthUITestClient` is selected only by an explicitly named Health scenario
with isolated in-memory Debug storage. It seeds synthetic pending/failed/blocked
work before the coordinator starts and supplies fake permission/write/delete results.
The screen still uses the real preference transaction and serialized executor.
No fixture opens a Health store; the type and seeding hook are absent from Release.
Permission rows expose a quantity label plus a separate accessibility status value.
See [the focused local UI exception](TESTING.md#focused-local-ui-execution-exception)
for the authorized local run; CI continues to exclude UI tests.

### Debug-only manual Health recovery

`iPhone/Debug/HealthRecoverySelection.swift` reads committed, live-drink succeeded-upload
snapshots for a half-open date interval and counts exclusions. `HealthRecoverySession`
owns preview, explicit execution, cancellation, partial counts and selection revalidation;
it never changes local persistence. `AppleHealthRecoveryClient` performs narrowly scoped
current-source/identity lookups, checks foreground/protected-data/write access before and
after queries, and writes via the existing frozen-payload factory. Query failures never
become absence. There is no permission request or deletion API in this boundary.

`DebugHealthRecoveryView` exposes the workflow only under Profile's Debug Developer
Tools. During confirmed execution, a Debug-only gate in `HealthExportCoordinator`
defers ordinary upload/cleanup work; an already-busy worker refuses acquisition.
Existing samples are skipped, conflicts stop, and retries start with a new preview.
No imported personal file, fixed incident selection, device gate or recovery launch
argument is part of the reusable tool. See [Testing](TESTING.md#debug-health-recovery-207)
for verification and the current-source/iCloud limitations.

## Watch Today (#211, #212, #213, #214, #176)

`Watch/` follows the app's responsibility-based folders: `App`, `Views`,
`ViewData` and `PreviewData`. The `WateredWatch` target explicitly compiles these
files with the existing `HydrationSnapshot`, `DrinkBreakdown`, `VolumeCalculation`,
`ProgressFormatter`, `LiquidUnit` and `VolumeFormatter` sources. The iPhone target excludes the Watch entry point,
views and simulator settings. It includes presentation and storage logic for unit coverage.

The Watch scheme targets watchOS 27.0+ and runs directly from Xcode.
The Watch Today UI reads from a dedicated shared-history replica. Debug uses
Development and Release uses Production. Today uses the existing hydration
calculation and rereads committed history after a cloud import or foreground return.
Today’s Drinks is the next vertical page after the overview and uses the same day
and visible entries as hydration progress. It shows name, amount in the iPhone’s
display unit, and time, newest first.
A retained deletion marker hides all copies of the same drink. Before preferences
arrive, the screen shows that it is waiting for iCloud history.

Add keeps Today mounted. The Crown steps through shared presets plus the selected drink’s default serving. A drink change applies its default until the user adjusts the Crown. Drinks without defaults retain the current amount. A rounded ounce label preserves the serving’s original ml. Touch selects an enabled drink beneath the amount when more than one is available. `WatchQuickLog` resolves the bundled
catalogue through the shared loader/resolver and retains the entry identity,
timestamps and captured facts on failure. Changing the amount creates a new draft
entry. `WatchHealthSession` commits to the same replica before the draft
reports success, Today reloads, or Add closes with a success haptic.
A completed draft ignores repeated submissions. HealthKit I/O runs after commit.
Logging needs the initial synced preferences, but no network for subsequent local
saves. Check [offline persistence and reconnection](TESTING.md#watch-quick-logging-213-211) on a signed pair.

Both widget extensions compile the shared `Shared/Resources/WidgetAssets.xcassets` catalog.
The catalog retains a small Watch-specific bitmap rendition for shared use; the
current Watch drop is drawn as a vector outline with quarter-step fills and a subtle
S-curve. The iPhone app target excludes this extension-only catalog.

The circular `WateredWatchWidget` complication reads the existing versioned widget
summary cache on the Watch. `WatchComplicationPublisher` publishes the exact
`WatchTodayHistory.snapshot` after a successful Today read (activation, local save,
cloud import or local day change). It reuses atomic protected-file publication and
requests a timeline reload only after a successful write; failed writes retry on
subsequent refreshes. The App Group shares only this regenerable summary between
Watch processes, not the database or a new iPhone-to-Watch transport.
The timeline clears yesterday's progress at midnight while keeping saved goal and
units. Missing cache and unknown estimates leave the ring empty and are identified by
VoiceOver. The drop rounds to the nearest quarter fill at 12.5%, 37.5% and 62.5%,
but stays at 75% until actual progress reaches 100%. Unknown uses an outline with
an explicit VoiceOver description. The centred drop has no visible percentage;
VoiceOver percentages match Today and the ring clamps at one turn. `watered://widget/today`
dismisses the logging sheet and selects the overview without logging a drink.
The extension supports only `accessoryCircular`. Frank confirmed physical signing
and final appearance; refresh timing and navigation use the #217 device checklist.

`WatchSimulatorHistory` prepares only the settings needed to open Today on the simulator. The same
Today and Add views run on the simulator and on device.
The iPhone app embeds WateredWatch under `Watch/`. Both apps and their widgets
inherit the project marketing version. Each app shares its own generated build
header with its widget. iPhone and Watch allocate independently.

Liquid height and ruler show estimated hydration against the goal. Text retains
above-goal percentages; the level clamps to the screen. Unknown has an explicit
label and no liquid; negative estimates clamp only for display. The goal reuses the iPhone unit model and volume formatter
for ml, US fluid ounces and imperial fluid ounces. The side ruler keeps compact
labels (l for metric, oz for US/imperial) and 1/2/5 intervals in the selected system; labels near the clock are omitted. The live view uses the iPhone’s saved goal and display unit.

The removable `WatchLiquidSurface` view owns the Depth-inspired two-layer wave
experiment, driven only by display fraction and activity. Its isolated
`WatchLiquidMotion` helper uses damped springs for level lag and signed wave surge.
Faster changes accumulate more impulse; reversal counteracts it. Frames run at up
to 30fps while settling, then stop on the exact target with a flat surface. Reduce Motion uses a static flat surface. Inactive/luminance-reduced presentation removes the liquid/ruler and uses a black
background. The surface and `watchLiquidText` modifiers share one `WatchLiquidEffect` instance.
The mask uses the foreground wave in screen coordinates to recolour only submerged
parts of the summary and scale, without duplicate accessibility elements or input
handlers. Removing these visual call sites and their effect instance leaves
hydration calculation, Crown input and layout intact. Accessibility
text sizes hide the decorative scale and allow vertical scrolling. These code
paths do not establish physical Always On or spoken VoiceOver acceptance.

The left Watch ruler reads `GeometryProxy.concentricCornerRadii` in its full-screen
coordinate space. Top/bottom marks use the corresponding leading corner radius
and point inward, while their rim intersection retains the hydration level's y
coordinate. Missing/zero radii use straight marks, with no device table or
width-based radius estimate. The Add control retains the reviewed 12pt bottom inset.

Today reads progress from committed history. The Digital Crown selects a serving
size while Add is open. The drinks page uses a native `.topBarTrailing` Add button and a
noninteractive, accessibility-hidden clear leading slot. This balances the toolbar
so watchOS centres its system time without adding another visible control. There is no custom clock or
private status-bar API. Add remains bottom-aligned with the reviewed 12pt inset.

The progress and goal share a trailing edge, including wrapped goal text. Add uses
native circular glass styling normally, retaining opaque outlined controls for
Increase Contrast or Reduce Transparency. Fluid-ounce label simplification is
tracked separately in #222 for 0.9.

### Shared-history write boundary (#176)

The iPhone and Watch targets share the replica transaction code. On Watch,
**Today’s Drinks → Apple Health** controls local consent. The switch never
prompts. **Review permissions** requests write access only on user action.
Creation uses the latest known grants. The worker checks current access before upload.
Watch status, retries and dismissal read the same local issue model as iPhone.
A missing device leaves pending work on that device. Manual recovery guidance
appears on Watch and under **Privacy & information** on iPhone.

`WatchHealthSession` opens a separate SwiftData store on activation. Debug uses
`WatchDevelopmentHealth` and Release uses `WatchProductionHealth`. Both use
`StorageModelOwnership.deviceLocalModels`, no app group and no CloudKit database.
Missing consent means off. The simulator uses an in-memory store and a fake
client. The explicit Debug Health test remains separate.

Watch Today forwards completed imports and local saves to the same worker.
Activation reads fresh history, so a change while inactive needs no retained
notification. Suspension cancels scheduled retries and prevents queued wakes
from starting. An outstanding request can still record its result. Reopening
uses the existing jobs and acknowledgements. A failed open allows retry without
resetting either store or replacing history with fixtures.

`Shared/Persistence/SharedHistoryWrites.swift` binds an explicitly supplied history/local-Health
pair to one owned `HealthExportCoordinator` with `.incompleteReplica` semantics. It
reuses the separate-store create and deletion transactions; callers cannot select
absence-as-deletion or automatic history purge. Creation rejects any existing UUID,
including retained marked rows. Deletion retains its first marker and captured facts;
Health cleanup completion does not remove the history row. There is no update/upsert,
full-record replacement, marker-clearing or correction API in this slice.

The boundary owns the worker for its store pair. `setActive` manages scheduling and
`reconcile` accepts arrival/reopen hints using persisted state; imports create no Health
work. A coalesced reconcile is not a completion barrier or cloud-delivery acknowledgement.
Creation reports success as soon as history commits.

The iPhone app with a replica routes create, delete and scene lifecycle through this
boundary. Remote-store changes and completed imports trigger fresh reads for
Today, Stats and Recents. Foreground refresh provides a fallback. Matching drink
UUIDs appear once in the app, and a persisted deletion marker hides every copy.
Health continues to use the original device-local store, and imports create no
Health work. Account-switch isolation for an active replica remains unverified.

### Watch drink availability (#234)

Profile → Syncing → Apple Watch lists catalogue categories under Drink availability.
Category screens select active drinks by stable catalogue ID. Still water remains
available; energy drink, sports drink and electrolyte drink are also selected initially.
`AppSettingsPersistence.saveWatchDrinkIDs` saves changes without changing drink facts
or goal history. The optional `PersistentAppSettings.watchDrinkSelection` attribute
stores sorted newline-separated IDs (catalogue IDs cannot contain whitespace).
Absent values use the initial defaults for existing stores. Unknown IDs are retained
for compatibility but are not shown in the current catalogue browser.

The existing shared CloudKit settings replica transports these choices to Watch.
`WatchTodayHistory.settings.watchDrinkIDs` exposes the last persisted selection offline.
This adds a CloudKit schema attribute: Production schema deployment and signed-device
receipt must be verified before release. Watch Add Drink (#238) shows a touch-controlled drink
selector below the amount when more than one enabled active definition is available. It uses
the selection captured when Add opens, catalogue ordering and default preparations.
Unknown/retired IDs are omitted. Still-water-only selection keeps the amount-only flow.
`WatchQuickLog` retains drink, amount and captured facts on failure; changing either
selection resolves a fresh entry. Success follows the existing local-save boundary.

`WatchPairingObserver` activates WatchConnectivity on iPhone and observes pairing
changes and active-Watch switches. Profile shows Apple Watch only after pairing is
confirmed. Reachability and app-installation state do not gate editing; a disconnected
paired Watch retains access. Pending session activation preserves the last confirmed
in-memory pairing state. Availability preferences remain stored when a Watch is unpaired.
