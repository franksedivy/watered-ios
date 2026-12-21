# Development CloudKit proof and review — #176 / #210

Recorded 7 December 2026 (Europe/Madrid), on
`feature/176-development-cloudkit-validation`, uncommitted changes based on
`e3604e828495d03e1ce1530478d8cb9ae50bd9a7`. No PR, release or production schema
promotion was performed. This is a bounded synthetic proof, not completion of #176.

## Device and build identification

CoreDevice device discovery and exact-bundle installed-app queries returned:

| Device | Model identifier | OS / OS build | Installed Watered |
| --- | --- | --- | --- |
| iPhone 15 Plus | iPhone15,5 | iOS 27.3 beta / 24C5049f | 0.7 (253) |
| Apple Watch Series 10 | Watch7,10 | watchOS 27.2.1 / 24S132 | 0.7 (1) |

The separately connected iPhone Air runs iOS 27.2.1 (24B156), with Watered 0.7
(242), so it must not be substituted for the newer diagnostic installation above.
The models/OS and installed versions were read after the test. The iPhone 15 Plus
installation matches the latest local diagnostic build; attribution to the guided
test follows the rebuild/run sequence, rather than an automated execution trace.
The exact earlier build used for the first-fixture run was not captured.

The final local device artifacts were built using Xcode 27.2 (27B52), iOS/watchOS
SDK 27.2. They have the same versions as the installations above:

| Artifact | Executable modification time, Madrid | Executable SHA-256 |
| --- | --- | --- |
| Debug-iphoneos/Watered.app | 7 December, 01:11:50 | `1087dfbca797aa2e20528c2880153a18850b20b14e296cc1158f723bfb036afd` |
| Debug-watchos/WateredWatch.app | 7 December, 01:14:27 | `ba58ba9b206ebfce0b4dd0b153408a05ae6fb0ee2bd55e6b452be1ceae93722a` |

Both local artifacts pass `codesign --verify --strict`. Their extracted signed
entitlements explicitly select `Development`, `CloudKit`, the shared container
`iCloud.com.franksedivy.wateredapp-ios`, and development APNs. Both built Info.plists
contain `UIBackgroundModes = [remote-notification]`. iPhone retains HealthKit and its
existing widget App Group; Watch has no HealthKit entitlement. Previously inspected
embedded development profiles permit the corresponding App IDs/container/environment.
Installed-app versions were queried without reading application data. Installed
executable hashes/signatures were not extracted; local artifact signatures do not
establish byte-for-byte identity of the installed binaries. Watch build 1 is reused
across revisions; aligning build numbers remains #221.

Reproduction tools: `xcrun devicectl list devices`, `xcrun devicectl device info apps
--device <device> --bundle-id <bundle>`, `codesign --verify --strict <app>`, and
`codesign -d --entitlements - <app>`. Raw device discovery stays outside Git because
it includes device identifiers and unrelated devices. No personal database was read.

## Development setup and schema

Frank created the shared container under Frank Sedivy Ltd., associated both App IDs,
updated the iPhone manual development profile and let Xcode update Watch automatic
signing. Cloud capabilities are in Debug-only entitlement files. Background remote
notifications apply across configurations, as required by Xcode's capability editor;
Release does not gain the CloudKit entitlement or diagnostic code.

Explicit initialization uses the three shared model types and only the isolated
`CloudKitDevelopmentDiagnostic-v1/synthetic.store`. The Development console screenshot
shows `CD_PersistentAppSettings` (19 fields), `CD_PersistentDrinkEntry` (37 fields),
`CD_PersistentHydrationGoalChange` (16 fields), plus `Users`. No Health record types
are shown. This is record-type presence evidence, not a complete exported-schema audit.
Frank added the Development-only `recordName` Queryable index to the drink record type
to allow console inspection. No production deployment/reset was requested or performed.

## Physical observations

The following are Frank's reported manual observations and supplied screenshots/logs,
not agent-run device tests or packet captures.

1. First fixture: iPhone verification initially reported absent. Watch saved UUID
   `17600000-0000-0000-0000-000000000001` while iPhone was powered off. The console
   displayed a drink record in the Development private database's Core Data zone;
   Frank confirmed `CD_id` matched and iPhone stayed off throughout save and query.
   After powering on iPhone, verification matched identity, amount, timestamps and
   captured facts. Watch relaunch/repeated save reported the matching record already
   stored. The cloud creation timestamp shown was 6 December 23:59:48 UTC.
2. Offline fixture: iPhone initially reported UUID
   `17600000-0000-0000-0000-000000000002` absent. With iPhone powered off and Watch
   Wi-Fi/cellular off, Watch reported a successful local save. Relaunch while still
   offline preserved the fixture; repeating save found the exact existing record.
3. Reconnect: with iPhone still off, Watch Wi-Fi was enabled and cellular remained
   off. Frank confirmed the second matching `CD_id` in the Development private
   database. After iPhone was powered on, both fixture verifications matched.

This supports durable offline synthetic saving, relaunch preservation, subsequent
Watch-to-cloud delivery without iPhone connectivity, and iPhone receipt of exact
captured facts. The reconnect path has explicit Watch Wi-Fi evidence; cellular upload
was not tested. No companion-app relay exists in this implementation.

The comparison covers UUID, amount/unit, all three dates, source, visibility and the
complete captured snapshot. Fixture 1 includes negative hydration, unknown caffeine
and known-zero water; fixture 2 includes unknown hydration, known-zero caffeine and
positive water. Independent fixture IDs are retained; there was no implicit reset.

## Automated and source checks

Five focused Swift Testing tests passed on macOS 27.2.1 (26B131), Xcode 27.2 (27B52),
including ten parameterized mismatch cases. They use actual source copies with
cloud-disabled synthetic stores; cover reopen, rollback/retry, both identities,
duplicate rejection and snapshot corruption. Command/log and compile-only iOS/watchOS
checks are recorded in [Testing at the fixture revision](https://github.com/franksedivy/watered-ios/blob/5a13bbf/Docs/TESTING.md#isolated-cloudkit-diagnostic-fixture-176-210).
No hosted iOS test run was dispatched; no simulator suite ran locally. Existing passed
tests were not repeated during this documentation-only review.

Full current tracked diffs, staged content and intended new source/plist/test files
were reviewed. Plist/project validation and `git diff HEAD --check` passed. Personal
history, legacy, Health and existing Watch diagnostic stores remain explicitly cloud
disabled. Only the new Debug path selects the private cloud container; no Health worker
receives it. Diagnostic events are fixed strings without identifiers or drink payloads.
The README edits and build-counter changes were pre-existing/user changes and preserved.

## Review finding and remaining limits

- **P2 — Schema initialization blocks the UI thread (fixed in the subsequent working tree).** The original main-actor diagnostic called
  synchronous store loading and `initializeCloudKitSchema()` directly from a button.
  Frank's initialization log included a system gesture-gate timeout. Move this work
  to a serial background operation with explicit busy state, keeping Core Data unload
  complete before SwiftData opening. The follow-up below implements this correction;
  the earlier schema/delivery evidence does not establish the corrected UI's device responsiveness.
- Core Data import/export cancellations occurred on intentional initialization-store
  teardown. Background scheduler code 3 messages also occurred during Watch saving.
  Subsequent console/device verification demonstrated delivery for these fixtures;
  the cause of the scheduler messages and general background reliability remain unproved.
- No additional actionable regression was found in the reviewed storage isolation,
  save/verification or target wiring. Source review is not full integration coverage.
- No real-history sync, account switching, remote-deletion safety, preference merging,
  multiwriter identity reconciliation, Health ownership, fresh-install restoration,
  prolonged background scheduling, cellular delivery or production schema was verified.
  These remain under #176/#177/#215 and release integration work.

All #176 acceptance criteria remain broader than this synthetic slice; neither #176
nor parent #210 should be closed or fully checked off from this evidence. No commit,
PR, issue mutation or release is part of this review.

## Background initialization correction

The subsequent uncommitted correction retains SwiftData as the runtime persistence
API. Core Data remains confined to the Debug-only development-schema bootstrap
documented in [Apple's SwiftData sync guide](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices).
It is not a migration to Core Data or a custom synchronization engine.

Core Data objects are created, used and unloaded on one serial background queue.
Only the store URL, container identifier and completion/error cross the queue boundary.
The shared model-type allowlist is nonisolated so model construction can occur there.
All removals are attempted before completion returns, including on initialization failure.
The process-wide observable state retains exclusion through navigation and cancellation;
SwiftUI shows a progress indicator and disables conflicting actions while busy.
Any operation failure clears busy state but requires restart before further setup/opening.

Eight focused macOS tests in two suites passed, including the ten existing mismatch
cases. Three new concurrency tests use controlled operations on the actual serial
queue: they prove the operation runs off the main thread, main-actor progress while it
is held, rejection of concurrent initialization/opening, cancellation retaining busy
state until completion, failure requiring restart, and cancellation before starting.
They do not invoke live CloudKit initialization or inject actual Core Data unload failures.
Command: `swift test --package-path /tmp/watered-176-fixture-tests`; log:
`/tmp/watered-176-background-tests.log`. Environment remains macOS 27.2.1 (26B131),
Xcode 27.2 (27B52); base revision remains `e3604e828495d03e1ce1530478d8cb9ae50bd9a7`.
Frank subsequently reported on 7 December that, after rebuilding and initializing on
iPhone, the progress indicator appeared, scrolling remained responsive and initialization
completed successfully. This is user-reported device acceptance; the exact new installed
build was not captured. The earlier local
artifact hashes and installed versions identify the pre-correction device proof.

Full compile-only integration checks passed with signing disabled: Debug `Watered`
`build-for-testing` for generic iOS Simulator and Debug `WateredWatch` `build` for
generic watchOS Simulator, both SDK 27.2. Logs:
`/tmp/watered-176-background-ios-build.log` (`TEST BUILD SUCCEEDED`) and
`/tmp/watered-176-background-watch-build.log` (`BUILD SUCCEEDED`). No simulator tests
or app launches occurred. The normal iPhone build step advanced the checkout counter.
The unchanged `WateredDebug.swift` logger produced a main-actor isolation warning;
App Intents metadata extraction also reported no framework dependency. Neither build
reported errors. No new logging-helper change was included in this focused correction.
Final diff/whitespace and local documentation-link checks passed.

After that acceptance, the progress indicator was moved into the trailing side of the
initialization button at Frank's request. This is a layout-only adjustment; its final
device appearance remains to be reviewed.


## Fresh receiver follow-up — 7 December 2026

Implemented as working-tree changes over `a03ec28266437c98df9857cc02ade58e1c0cf5a9`.
That base passed [hosted iOS unit CI](https://github.com/franksedivy/watered-ios/actions/runs/47797897674).
The new receiver and third identity are synthetic only; no existing store is removed.
The local fixture intentionally matches the first fixture's facts with a different UUID.
The pre-save absence check establishes observed ordering, not exact import timing.

Validation of this follow-up: 11 focused tests in two suites passed using a temporary
macOS package with cloud-disabled stores (Xcode 27.2, 27B52). iOS and watchOS 27 SDK
source typechecks passed. Diff whitespace check passed. These are local tests and
compiler checks, not simulator suites or CloudKit delivery evidence. Hosted tests
have not run on these new edits at the time of local validation. Device results follow;
general UI/accessibility review remains pending.
No personal-store integration, PR, merge or production schema changes were made.

### Physical-device acceptance reported by Frank

On 7 December 2026 Frank rebuilt both apps and reported this sequence:

1. On the iPhone, starting the separate fresh receiver saved the local third fixture;
   both restored fixtures were absent at the pre-save check.
2. The receiver subsequently reported all three fixtures matching exactly once.
3. After app relaunch and **Resume restoration store**, all three still matched exactly once.
4. The Watch's original synthetic store also reported all three matching exactly once.

The verifier compares UUID, amount/unit, logged/created/updated timestamps, source
and captured catalogue facts. The third fixture deliberately has the first fixture's
facts but a separate identity. This supports synthetic fresh-store restoration with
local saving, durable receiver convergence and reverse delivery to Watch. The absence
check does not establish the precise instant of CloudKit import relative to the save.

These are user-reported physical-device results, not agent-observed device logs.
Exact installed build numbers, device models/OS versions and binary hashes were not
recaptured for this follow-up; earlier device metadata must not be treated as fresh
attestation. The source was the restoration working tree over `a03ec28`. No store reset
or production setup was requested. New-install personal-history migration, account
changes, concurrent deletion, repeated/stale deliveries, preferences and Health
cleanup remain outside this evidence. #176 is not complete.

Focused review found no blocking issue in this slice. The receiver refuses a second
fresh start, resume preserves storage, cloud selection is explicit, and all changes
remain Debug-only. Automated local insertion ordering is not described as cloud
transport coverage. README and existing build-counter edits are excluded from this
focused commit.


## Deletion conflict diagnostic — implementation, 7 December 2026

Working-tree follow-up over `dab99589948c852f5557018d84b0996907ac9c31`.
A fourth fixed identity is created explicitly on iPhone for a one-run physical
row-delete versus disconnected Watch timestamp-update experiment. The original
three fixtures and their verification remain unchanged. No Health jobs, custom
conflict resolver, tombstone, production configuration or automatic reset is added.

13 focused cloud-disabled macOS tests passed on Xcode 27.2 (27B52), including failed
mutation rollback, preservation of the original fixtures, missing-row update refusal,
reopen and duplicate rejection. Log: `/tmp/watered-176-conflict-tests.log`.
These tests validate local diagnostic operations, not server conflict behavior.
At initial implementation, physical deletion propagation, stale update reconciliation
and post-relaunch results were pending; subsequent observations are recorded below. Follow the ordered procedure in `Docs/TESTING.md`; never recreate the
fourth identity after deleting it during the run. No acceptance checkbox is closed.

Both iOS and watchOS SDK 27.2 source typechecks passed. Full focused diff and
whitespace review passed. These edits remain uncommitted and have not run hosted CI.
The explicit setup button must not be reused after deletion; it is not a durable
anti-resurrection mechanism. A returned fourth record must be recorded as an outcome,
not removed or recreated to produce a passing result.


### Fourth-fixture physical observation: unresolved convergence

Frank reported the following sequence on 7 December 2026 after rebuilding both apps:

- Original fourth fixture matched on both devices and its `CD_id` was present in
  the Development private Core Data zone.
- iPhone Wi-Fi, cellular and Bluetooth were disabled; Watch Wi-Fi/cellular were off.
  iPhone deleted the fourth row locally and it remained absent after app relaunch.
- Only iPhone Wi-Fi was restored, with Bluetooth still off and Watch isolated.
  CloudKit then showed only the original three records; the fourth was absent.
- Watch saved its stale fourth-row timestamp edit while offline. After relaunch
  the updated fixture still matched locally.
- Watch Wi-Fi was restored. iPhone and CloudKit remained without the fourth row,
  but Watch continued reporting the updated fourth row, including after relaunch.
- A button-entry Debug log confirmed that the local check action executed. Frank
  subsequently left the Watch diagnostic open for two minutes; no CoreData+CloudKit
  messages appeared, only the button log. Watch remained updated; cloud had three rows.

Interim outcome: **unresolved convergence**. No server resurrection was observed, but Watch
had not converged with the confirmed cloud deletion. This is neither a pass nor proof
of an eventual resurrection. Absence of console messages does not prove sync ran or
identify a cause. Exact elapsed reconnect time, installed binary/build and OS metadata
were not recaptured. No follow-up data mutation or cleanup is authorized by this result.

A Debug-only observer now registers before explicit diagnostic store opening/schema
initialization. It observes Apple's process-wide `eventChangedNotification`, logging
setup/import/export start and completion plus sanitized fixed error categories. It does
not open stores itself, request sync, fetch event history or associate an event with a
fixture. No UUIDs, store identifiers, error descriptions or userInfo contents are logged.
Wrapped errors are inspected to a bounded depth; partial-record error details are omitted.
This will observe future notifications, not retrospectively diagnose the preceding run.
Existing stores and fixtures remain intact. Subsequent physical observations follow.

Event diagnostics validation: 16 focused cloud-disabled macOS tests in three suites
passed on Xcode 27.2 (27B52), including observer registration/removal, start-versus-end
classification and sanitized wrapped/partial errors. Both iOS and watchOS SDK 27.2
source typechecks and whitespace checks passed. Log: `/tmp/watered-176-event-tests.log`.
These working-tree changes over `dab9958` have not run hosted CI and are uncommitted.
No simulator suite or physical cloud operation was run by the agent for this addition.


### Subsequent outcome: delayed convergence, no resurrection observed

On 7 December 2026 Frank supplied Watch console output showing successful setup,
import and export event completions after reopening the existing store. Background
scheduler messages about an already running/updated export task also appeared.
These process-wide events alone do not establish delivery of a particular fixture.

The subsequent fixture checks supplied the outcome evidence:

- Watch reported the fourth fixture absent locally.
- Frank confirmed that iPhone and CloudKit Console still showed it absent.
- After relaunching both apps and reopening the same stores, the fourth fixture
  remained absent on both devices; all three original fixtures matched exactly once.

Result: **delayed convergence with no resurrection observed** for this deletion-first
ordering. The initial stale Watch observation remains part of the evidence rather
than being discarded. Total reconnect-to-convergence latency was not measured; the
intervening rebuild/relaunch and observation steps prevent attributing resolution to
a single trigger. This finite observation does not prove permanent non-resurrection,
reverse arrival ordering, arbitrary stale devices, or Health cleanup correctness.
The experiment tested native physical deletion with a timestamp-only stale edit,
not the Health-retained hidden-record path. #176 remains open.

A read-only inspection of the latest local Watch artifact found version 0.7 (1),
Xcode build 27B52, SDK watchos27.2, executable modified 7 December 2026 17:53:05 UTC,
SHA-256 `610afeaae534bc1564dfbf61ea475604948528d0df1bce702bf61bb32a689913`.
The signature validated. Signed entitlements selected Development, development APNs,
and `iCloud.com.franksedivy.wateredapp-ios`; the embedded development profile permitted
these and expired 6 December 2027 23:16:59 UTC. Built background modes included
`remote-notification`. Source explicitly opened the existing synthetic path with the
private container, registering the observer first. This was local artifact inspection,
not a hash comparison with the installed Watch binary. No stores were altered.

Focused review found no blocking issue in the diagnostic slice. Expected limitations
remain explicit: setup can recreate the fixed identity if manually misused, observations
are process-wide, event errors omit private details, and successful events are not
fixture acknowledgements. No product conflict policy or personal-store integration was
added. README and build-counter changes are excluded from this commit.


## Reverse arrival diagnostic — fifth fixture, 7 December 2026

Working-tree follow-up over `a4ae9b2be0d49ef4098dc7b99f054a80a943f995`.
That base passed [hosted iOS unit CI](https://github.com/franksedivy/watered-ios/actions/runs/47885210260).
The fifth UUID ends in `0005`; the previous four fixture identities/facts remain unchanged.
An explicit scenario selector restricts deletion/update checks to the fourth or fifth
identity, with the existing fourth scenario retained as the default. The new procedure
queues deletion on offline iPhone, verifies the Watch timestamp update on the server
first, then reconnects iPhone. This is a timestamp-only conflict probe, not a product
conflict resolver. Physical results are recorded below.

17 focused cloud-disabled macOS tests in three suites passed with Xcode 27.2 (27B52),
including fifth-identity isolation and rollback in separate local test stores. Log:
`/tmp/watered-176-reverse-tests.log`. Both iOS/watchOS SDK 27.2 source typechecks and
whitespace review passed. These edits have not run hosted CI, remain uncommitted, and
were not run against device stores by the agent. No PR, merge, reset or production work.


### Reverse-order physical acceptance reported by Frank

On 7 December 2026, after rebuilding both Development apps, Frank confirmed:

1. The original fifth fixture matched on both devices and its `CD_id` was present
   in the Development private Core Data zone.
2. iPhone Wi-Fi, cellular and Bluetooth were disabled. Watch stayed online via Wi-Fi.
3. iPhone deleted the fifth fixture offline; local absence survived app relaunch.
4. Watch saved its fifth-fixture timestamp update while iPhone remained offline.
   CloudKit's stored `CD_updatedAt` was confirmed as 14 November 2023 22:14:22 UTC
   (1700000062), establishing server acceptance of the update before iPhone reconnect.
5. After reconnecting only iPhone Wi-Fi, the fifth fixture was absent on iPhone,
   Watch and in CloudKit Console.
6. After relaunching both apps, fourth and fifth fixtures remained absent on both;
   all three original fixtures matched exactly once.

This supports convergence without observed resurrection in the tested update-first,
queued-delete-second ordering, complementing the fourth-fixture deletion-first test.
It is a finite observation of a timestamp-only edit on isolated synthetic stores,
not proof for every stale-device conflict, retained Health-cleanup record or account
change. Exact convergence latency and installed build hashes/models/OS versions were
not recaptured for this follow-up. These are user-reported physical results, separate
from local unit tests and hosted CI. Source was the fifth-fixture working tree over
`a4ae9b2`. Existing fixtures were preserved; no reset or production change was made.

Focused review found no blocking issue. The scenario selector restricts operations
to the intended conflict identity, defaults preserve fourth-fixture behavior, and
the original-three verifier remains independent. README/build-counter edits are
excluded. #176 remains open pending integrated restoration, repeated-delivery and
broader conflict evidence, preference convergence, and Health/recovery boundaries.


## Health import and deletion-cleanup checks — 7 December 2026

Test-only working-tree follow-up over `23a1c0ab260de21bcbcf9799b1c0a6a4b83c12cc`
(#176, #215, #177, parent #210). That base passed
[hosted iOS unit CI](https://github.com/franksedivy/watered-ios/actions/runs/47894868199);
that run does not cover these new tests.

`SeparatedHealthWorkerTests` now exercises the real separated-store coordinator
with temporary synthetic history/Health databases, explicit CloudKit `.none`, and
a recording fake Health client. No personal database, diagnostic device store or
Apple Health store was opened. Direct history insertion/removal models already-delivered
changes; it does not simulate CloudKit transport or prove remote notification handling.

- Imported history creates no jobs or Health writes with consent initially enabled
  or disabled, through subsequent consent changes and repeated processing.
- History-only removal during a suspended upload preserves the in-flight job until
  its callback. Both success and temporary failure then clean up the same identity,
  without overlapping Health operations or repeated cleanup after acknowledgement.
- An existing cleanup job survives history removal, disk reopen and repeated recovery
  with its retry state intact. A fake authorization failure preserves cleanup; a later
  successful retry removes the job. Cleanup needs no retained drink payload and does
  not create an upload.
- A characterization test confirms the unsafe partial-replica case: missing history
  cancels staged local work and turns a previously acknowledged upload into cleanup.
  This is evidence of the existing authoritative-local-history precondition, not an
  approved cloud behavior. Green tests here must not be interpreted as resolving it.

### Checks and review

21 tests in three suites passed using current repository sources copied into a
throwaway macOS Swift package: `SeparatedHealthWorkerTests`, `SeparatedDrinkSaveTests`
and `SeparatedDrinkDeletionTests`. Four new test functions include two parameterized
pairs. Environment: macOS 27.2.1 (26B131), Xcode 27.2 (27B52); log:
`/tmp/watered-176-health-safety-tests.log`. This is a local macOS persistence/worker
probe, not an iOS simulator suite, hosted run or physical HealthKit acceptance.
No production behavior or CloudKit configuration changed. Review covered the complete
focused test diff, including fake-client failure bookkeeping and temporary-store cleanup.
Unrelated README/build-counter edits remain excluded.

### Remaining safety boundary

Keep the Health worker attached only to authoritative local history. Before personal
cloud integration, #215/#177 need an explicit contract distinguishing imported history,
local creation and confirmed deletion from history that has not arrived, while preserving
device-local consent, captured eligibility and durable cleanup. These checks neither
select Health export ownership nor establish account-switch/reinstall safety. Existing
synthetic CloudKit fixtures remain intact; no PR or merge was made.


## Incomplete-history Health contract — 7 December 2026

Working-tree implementation over `348604cf15b1991789049ba8df0e77ba6470d707`.
An explicit `HealthHistoryPolicy.incompleteReplica` now preserves staged, pending and
acknowledged local jobs when history is absent. Uploads wait for a present drink;
absence after an in-flight callback does not manufacture deletion. Existing cleanup
jobs remain durable evidence of previously prepared deletion and retain retries.
A persisted `deletedAt` marker authorizes cleanup after any live upload settles.
Incomplete-history recovery retains that marker rather than purging it. Default
`.authoritativeLocal` callers keep their existing behavior; no personal caller opts in.

The policy is passed through save recovery, deletion recovery and worker attachment.
Missing-row retries wait for an explicit processing/wake call after arrival rather than
spinning on an overdue timer. This slice does not implement CloudKit delivery wake-ups,
remote tombstone ingestion, deletion-marker retention/compaction policy, account identity,
or export ownership. A delete request for a row not locally present still cannot create
a marker; supporting that operation requires a separate durable deletion representation.
Do not attach personal cloud stores based on these tests alone.

Local verification uses cloud-disabled temporary stores and a fake Health client:
24 tests in three suites pass on macOS 27.2.1 (26B131), Xcode 27.2 (27B52).
Log: `/tmp/watered-176-partial-import-tests.log`. New checks cover staged work across
physical store reopen and delayed arrival, pending retry preservation followed by one
upload, and absent-versus-explicitly-deleted history during a suspended upload. Existing
blocked-cleanup/reopen/retry checks run under both policies. No real Health I/O, personal
data, device fixture mutation or simulator suite was used. These source changes have
not yet run hosted iOS CI. No PR or merge; README/build-counter edits remain separate.


## Durable marker and arrival diagnostic — 7 December 2026

Working-tree follow-up over `9b400e67ab62fbb1a6f3a8fd958fccd06639ed29`. Added a Debug-only
Watch writer and iPhone receiver for fixtures six/seven in a new local diagnostic history
path. The private Development container/schema remain unchanged. Existing five identities
and stores are not mutated. The iPhone Health job database uses explicit `.none`; its
only client is a durable fake recording synthetic call counts. No Apple Health store is opened.

The sixth row receives a retained `deletedAt` marker. The receiver seeds a prior local
acknowledgement only by explicit action before deletion, then uses `.incompleteReplica`
recovery to prepare cleanup from the persisted marker. Seventh prior local work must be
seeded while its row is absent. Arrival wakes the same worker; import itself creates no
eligibility. Validation fails closed for duplicate/unexpected fixture facts. Completed
cleanup cannot be reseeded, and marked fixtures cannot be recreated by setup controls.

[Apple TN3164](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer)
describes remote-change notifications for imported store changes and CloudKit events for
operation state. Both are used here only as process-wide wake hints, with fresh SwiftData
reads deciding the action. Opening/reopening and foregrounding the diagnostic also reconcile;
a separate read-only Inspect control allows device evidence to distinguish automatic arrival
from manual fallback. The observer is registered once per retained receiver.

29 local macOS tests in four suites passed with Xcode 27.2 (27B52), macOS 27.2.1 (26B131),
using temporary cloud-disabled stores. Five new tests cover durable marker cleanup and
receipt reopen, notification-driven arrival, imports without jobs, missed-notification
restart recovery, and invalid marker rejection. Log: `/tmp/watered-176-arrival-tests.log`.
iOS/watchOS SDK 27.2 source and SwiftUI typechecks passed with Swift 5 and the project
isolation settings. The iOS check reported an existing `WateredDebug.swift` logger
actor-isolation warning; that unchanged helper was not modified. These are compilation checks,
not simulator suites or physical cloud acceptance. New code has not run hosted CI or been
installed by the agent. Device procedure is in `Docs/TESTING.md`.

Limitations: notifications are not attributed to a specific SwiftData store; correctness
uses isolated persisted facts. Fake receipts are call counts, not a transactional guarantee
with job acknowledgements across termination. Marker compaction, account transitions,
real export ownership and personal-store integration remain unimplemented. The normal
AppStores and Watch Today behavior are unchanged. No PR, merge, reset or production work.


### Durable marker and arrival physical acceptance reported by Frank

On 7 December 2026, using rebuilt iPhone and Watch apps from the diagnostic working
tree over `9b400e6`, Frank reported:

1. Watch opened the separate marker writer and created fixture six. iPhone's fake
   receiver imported the original with no job and zero fake deletes. Explicit seeding
   then produced a succeeded prior acknowledgement with zero fake deletes.
2. iPhone Wi-Fi, cellular and Bluetooth were disabled; Watch remained on Wi-Fi.
   Watch saved the sixth marker. CloudKit Console's Development private database
   retained the matching `CD_id` with `CD_deletedAt` = 14 November 2023 22:18:20 UTC
   (1700000300), while iPhone was still offline.
3. After enabling only iPhone Wi-Fi, the receiver reported marker present, job none,
   fake deletes 1 without tapping Reconcile. After relaunch/reopen, that state and
   count remained unchanged. Watch was left unchanged.
4. Before creating fixture seven, iPhone explicitly seeded its waiting local job.
   Seventh remained absent, job awaitingDrink, fake saves 0 after relaunch/reopen.
5. Watch created fixture seven. The open iPhone receiver automatically reported
   seventh present, job succeeded, fake saves 1 without tapping Reconcile.
6. After another iPhone relaunch/reopen, sixth remained marker present/job none/fake
   deletes 1; seventh remained present/job succeeded/fake saves 1. Watch was unchanged.
   Console subsequently confirmed the seventh matching `CD_id` in Development private data.

These observations support durable-marker cleanup and delayed-arrival resumption with
one fake call each, retained across the tested relaunches. Automatic processing occurred
without manual Reconcile; this does not distinguish remote-change from import-event or
foreground wake sources, nor measure latency. This is fake Health I/O, not physical
Apple Health export/deletion acceptance or an exactly-once crash guarantee. Device models,
OS versions, installed build numbers and binary hashes were not recaptured for this run.
Earlier fixture contents were not re-audited in this device sequence; the diagnostic
operations target only six/seven and local isolation tests preserve the original five.

Focused review covered the full source/UI/test diff and new files: explicit synthetic
paths and private-container selection, local-only Health configuration, fixed fake-client
identities, retained marker validation, guarded seeding, observer coalescing and durable
receipts. No blocking issue found within this diagnostic scope. Existing account,
compaction, ownership and personal-integration limitations remain open. README/build-counter
changes are excluded from the commit. No PR or merge is requested.


## Retained-marker stale-edit probe — implementation, 7 December 2026

Working tree over `83dbec50bbd8b2b7e141ae2aeaa8f769eeb1c832`. New eighth UUID only;
existing synthetic stores are reused without resetting or changing earlier identities.
iPhone creates/marks; offline Watch changes only the original row's `updatedAt`.
The verifier distinguishes absence, original, marker-free edit, marked original and
marked edit, validating all other captured facts and exact marker/edit dates. It reports
no global convergence result. Setup refuses post-original states; stale edit refuses a
locally marked/missing row; marking refuses an already edited row, preventing test actions
from concealing a bad outcome. No Health jobs are created for fixture eight.

31 local macOS tests in four suites passed on Xcode 27.2 (27B52), macOS 27.2.1 (26B131).
Log: `/tmp/watered-176-retained-marker-tests.log`. Added isolation/preservation, mutation
rollback, recreation refusal and state-verifier coverage; the simulated merged row in
unit tests is not native CloudKit conflict evidence. iOS/watchOS SDK 27.2 source typechecks
passed (the unchanged iOS debug logger still emits its actor-isolation warning),
separately from physical acceptance. No hosted CI pass for this change is claimed here.
Physical procedure is in `Docs/TESTING.md`; the subsequent device results follow below. No personal data, PR,
merge, production schema change or fixture reset. README/build-counter edits stay separate.


### Eighth-fixture physical acceptance reported by Frank

On 7 December 2026, with both apps rebuilt from this working tree over `83dbec5`:

1. Both devices reported the original eighth fixture exactly once with marker absent.
   Development CloudKit Console confirmed its matching `CD_id` and empty `CD_deletedAt`.
2. Watch Wi-Fi/cellular were disabled. iPhone Bluetooth was disabled in Settings and
   iPhone remained on Wi-Fi. iPhone marked the eighth fixture deleted; the retained
   marker with original timestamp survived iPhone relaunch/reopen.
3. While Watch remained offline and untouched, Console confirmed the retained eighth
   row with `CD_deletedAt` = 14 November 2023 22:20:00 UTC (1700000400).
4. Offline Watch saved the stale timestamp edit. Marker-free edited state survived
   Watch relaunch/reopen while Watch networking and iPhone Bluetooth remained off.
5. Watch Wi-Fi was enabled, cellular stayed off, and iPhone Bluetooth remained off.
   Both devices subsequently reported exactly one row retaining the marker and stale
   edited timestamp. Console confirmed both `CD_deletedAt` = 1700000400 and
   `CD_updatedAt` = 14 November 2023 22:21:40 UTC (1700000500) on the eighth row.
6. After relaunching/reopening both stores with connectivity unchanged, both still
   reported the retained marker and edited timestamp exactly once.

This demonstrates retained-marker convergence alongside the tested timestamp-only
stale edit, including after relaunch, with no observed resurrection. It is not proof for
full-record replacement, arbitrary content edits, the reverse ordering, long-offline
marker compaction or every conflict. No Health job was seeded for eight. Earlier fixture
contents were not re-audited during this physical sequence; local isolation tests cover
preservation of the other seven fixtures. Device results are user-reported; exact installed
build numbers, binary hashes, device models/OS versions and convergence latency were not
recaptured. No personal store or Apple Health data was used by these actions.

Focused review covered the full source/UI/test diff, fixed eighth-identity selection,
precondition guards, rollback and independent marker/edit verification. No blocking issue
found within this diagnostic scope. Existing logger warning remains outside this change.
README and build-counter edits are excluded; no PR or merge.


## Ninth-fixture retained-marker reverse arrival — implementation, 7 December 2026

Working tree over `379cd54279290d5a3adbe9ff927266f94b7d78af`. Explicit scenario selection
adds UUID ending `0009` to the retained-marker diagnostic; existing callers default to
fixture eight. All fact checks, marker/edit dates, precondition guards and rollback remain
shared. New UI controls select nine only. No new Health job, store reset or personal data.

32 local macOS tests in four suites passed using Xcode 27.2 (27B52), macOS 27.2.1 (26B131),
with cloud-disabled temporary stores. Added ninth-identity isolation against a retained
eighth marker, rollback, distinct edited/merged-state verification and recreation refusal.
Log: `/tmp/watered-176-ninth-tests.log`. The simulated merged row tests the verifier only;
physical reverse-arrival acceptance remains pending. Procedure is in `Docs/TESTING.md`.
iOS/watchOS SDK 27.2 source typechecks passed; the unchanged iOS debug logger retains
its actor-isolation warning. These checks are separate from hosted CI and device evidence.
No hosted test or physical convergence result is claimed for this working tree. No PR or
merge; README/build-counter edits remain separate.


## Ninth wiring review and fresh tenth restart — 7 December 2026

Frank reported both devices/cloud initially had the original ninth fixture without a
marker. With iPhone Wi-Fi/cellular/Bluetooth off and Watch online but reportedly untouched,
iPhone then reported edited ninth, marker absent when the marker step was attempted;
a read-only recheck returned the same state. Cloud values at that point were not supplied.
No deletion marker or reverse-order convergence was established. Preserve this as an
unresolved run, not a passing test or proof of resurrection.

Source review found iPhone ninth Mark wired to `.mark` with `.editFirst`; that branch
changes only `deletedAt` and refuses an already edited row. Watch Edit alone changes
`updatedAt`. No source wiring defect was identified. This does not verify the installed
binary or establish the cause of the observed state. No device store was read or changed
by the agent. Ninth mutation controls are removed from the UI; its read-only check remains.

A new `.editFirstRestart` selects UUID `17600000-0000-0000-0000-000000000010` with separate
tenth controls. Existing identities/facts remain unchanged. Fixed Debug logs distinguish
create/mark/edit requests without payloads. A regression test preserves a synthetic edited
ninth row while marking tenth, checks marked-original state (timestamp unchanged), and
confirms marking the edited ninth is refused. No real stores or Health samples are touched.

33 local macOS tests in four suites passed on Xcode 27.2 (27B52), macOS 27.2.1 (26B131).
Log: `/tmp/watered-176-tenth-tests.log`. iOS/watchOS typechecks and the new UI wiring are
checked separately from physical acceptance. Tenth device proof and hosted CI remain pending.
The procedure now targets ten; no PR, merge, reset or commit was requested. Unrelated
README/build-counter changes remain untouched.


## Tenth-fixture reverse-order device evidence — 8 December 2026

Frank reported the following physical-device sequence on the ninth/tenth working tree
based on `379cd54279290d5a3adbe9ff927266f94b7d78af`, after rebuilding both apps:

1. Fixture `17600000-0000-0000-0000-000000000010` was original exactly once on both
   devices and present with matching `CD_id` and empty `CD_deletedAt` in Development
   private CloudKit.
2. iPhone Wi-Fi, cellular and Bluetooth were disabled; Watch stayed on Wi-Fi.
   iPhone retained the marker with original timestamp, exactly one row, including
   after relaunch/reopening the fake Health receiver while still fully offline.
3. Watch saved its timestamp-only edit. Before iPhone reconnection, Console showed
   `CD_updatedAt` = 14 November 2023 22:21:40 UTC (1700000500), with `CD_deletedAt`
   empty. This establishes edit-first server arrival despite the earlier local marker.
4. Only iPhone Wi-Fi was re-enabled; cellular and Bluetooth remained off. Both devices
   reported “Tenth marker retained with stale edited timestamp; exactly one row.”
   Console retained `CD_deletedAt` = 14 November 2023 22:20:00 UTC (1700000400) and
   `CD_updatedAt` = 14 November 2023 22:21:40 UTC (1700000500).
5. After relaunch and reopening both stores, both devices still reported that combined
   state exactly once. Connectivity was unchanged; no further edits were reported.

This completes the timestamp-only edit-first retained-marker proof. No resurrection
was observed in this sequence. It does not prove arbitrary product edits/full-record
writes, long-offline safety, marker compaction or product integration. Ninth remains an
unresolved preserved anomaly; tenth does not explain or repair it. No Health job was
seeded for tenth. Existing fixtures were preserved by scoped actions and local isolation
tests, not re-audited in this physical sequence. Personal data was outside these stores.

Evidence is user-reported. Exact installed binary hashes, device models/OS versions and
build numbers were not recaptured for this sequence; convergence latency was not measured.
The existing 33-test macOS result and SDK typechecks above cover the unchanged source;
no local simulator suite was run. Full focused source/UI/test/documentation diff reviewed:
scenario identities, read-only ninth UI, tenth action routing, scoped field writes,
preconditions, rollback and independent marker/edit verification. No blocking finding in
this diagnostic scope. Whitespace and changed documentation link targets checked before
commit. Hosted CI for the resulting commit is recorded on #176 separately. README and
BuildNumber.txt remain excluded; no PR or merge.

## Shared-history write boundary — 8 December 2026

Uncommitted source over `4e5653a42dad5fd529b56e8fb4d46750f8f37485` adds
`SharedHistoryWrites`, using existing save/delete/worker implementations with a fixed
incomplete-replica policy. No store-opening, personal caller, CloudKit environment,
fixture or Health permission changes. No edit feature or new cloud fixture is added.
Frank agreed to retain marked rows without automatic expiry for now, including their
captured details. Cleanup completion must not purge those shared rows.

36 tests in four suites passed in the isolated macOS Swift package, with explicitly
cloud-disabled stores and fake Health clients, on Xcode 27.2 (27B52), macOS 27.2.1
(26B131). New boundary tests cover disk reopen/repeated deletion preserving the original
marker; rejected marked-UUID reuse; failed creation without false history success;
missing history preserving staged intent; later arrival processing only existing work;
and deletion during a suspended upload followed by one cleanup with its marker retained.
Log: `/tmp/watered-176-write-boundary-tests.log`. These are local persistence/worker tests,
not simulator, physical-device, actual Health or native cloud-convergence evidence.

The iOS SDK 27.2 source typecheck is recorded in
`/tmp/watered-176-write-boundary-typecheck.log`; the existing debug logger actor-isolation
warning remains. No hosted CI has run on this uncommitted change. Source and test diff
review includes the new file, fixed logs, mandatory replica semantics and single-worker
ownership. Architecture describes the integration gaps; #176 remains incomplete and
ninth remains unresolved. No PR or merge; unrelated README/build-counter edits excluded.

## Actual app routing through the boundary — 8 December 2026

Uncommitted tree over `4e5653a` now routes ordinary iPhone creation/deletion and scene
lifecycle through `SharedHistoryWrites` only for `-debugSharedHistoryCheck`. Configuration
forces in-memory storage and the successful fake Health client, ignores competing Health
scenario arguments and remains disabled in Release. Consent still requires an explicit
app action. Health status/consent UI shares the boundary worker. Synthetic launches have
no production widget publisher, preventing synthetic summary publication into the App Group.
Normal personal storage/worker selection is unchanged. Existing cloud fixtures are not opened.

39 tests in five suites passed on Xcode 27.2 (27B52), macOS 27.2.1 (26B131), including
launch isolation/selection and the prior boundary tests. Log:
`/tmp/watered-176-app-routing-tests.log`. Full iPhone app source typecheck using the existing
Xcode source list plus the new boundary passed against iOS SDK 27.2; existing logger
actor-isolation warning only (`/tmp/watered-176-app-routing-typecheck.log`). This was source
compilation, not an app build, simulator run or physical check. Two app-flow UI regressions
were added for create/delete and failed-save retry but have not run. No hosted CI was
requested for this uncommitted slice. Diff/whitespace review completed; no PR or merge.

Remaining integration gates: execute the isolated app-flow checks; implement durable
cloud migration/account isolation; connect imported-history refresh and recovery hints;
resolve original-creation Health ownership before real Health use. Watch product creation
and preferences remain separate #176 dependencies. In-memory mode intentionally does not
prove app relaunch restoration. No acceptance checkbox for integrated cloud delivery is
claimed by this routing change.


## User-reported iPhone app-flow acceptance — 8 December 2026

Frank rebuilt and ran the working tree over `4e5653a` with
`-debugSharedHistoryCheck`, confirmed the synthetic/fake-Health/reset-on-launch banner,
and reported these actual app-flow results:

- With Health unchanged, saving 330 ml still water closed the sheet, showed 330 ml on
  Today and exactly one Stats row. Deleting it closed detail, emptied Stats and restored 0 ml.
- Enabling Health in Profile kept the toggle on, showed all categories allowed and opened
  no real Health permission sheet. Saving another 330 ml drink produced one Stats row,
  330 ml Today and completed fake export without pending/failed work. Deleting it restored
  empty Stats/0 ml and no pending/failed cleanup.
- Another 330 ml save survived background/foreground without process termination: one
  Stats row, 330 ml Today, no pending/failed Health work.
- A fresh launch also enabled `-uiTestingFailFirstDrinkSave`. First save showed the failure
  alert and preserved 330 ml in the form. Retry closed the sheet and produced exactly one
  Stats row and 330 ml Today. No duplicate from the failed attempt was observed.

These are user-reported physical UI outcomes with in-memory synthetic storage and fake
Health, not actual Health samples or cloud delivery. Installed binary hash/build number,
device model and OS version were not recaptured. Background/foreground is not termination
recovery; reset-on-launch mode cannot prove persistent app restoration. Repeat-drink flow
was not separately exercised. The added automated UI cases remain unexecuted.

Full focused diff reviewed, including the new boundary, launch gate, shared worker,
create/delete routing, isolation from widget publication, tests and documentation. No
blocking finding within this scope. Existing 39-test macOS result/full-app SDK typecheck
cover the unchanged source; docs/whitespace checked without repeating passed suites.
The user's local Run arguments, README and build counter are excluded from the commit.
The retained-row policy is implemented in the boundary; personal migration, remote import
refresh, ownership and broader convergence remain open. Hosted CI is linked on #176 for
the resulting commit. No PR or merge.

## Persistent isolated app cloud wiring — 8 December 2026 (container/gate proposal superseded below)

Working tree over `1e59b13c91f657ee46167fd16495d40938ccebc3`. Adds an explicitly selected
Debug persistent app mode, separate local directory and dedicated container identifier
`iCloud.com.franksedivy.wateredapp-ios.app-validation`. A separate container is needed
because a different local store URL does not isolate existing cloud fixtures from the
app's editable history. No portal registration or remote schema operation was performed.
Container assignment/development profile refresh and signed-entitlement inspection remain
required before physical execution. Existing diagnostics, personal stores and widgets
are not opened/published by this mode. No personal data or existing fixture was changed.

42 local macOS tests in five suites passed on Xcode 27.2 (27B52), macOS 27.2.1 (26B131):
`/tmp/watered-176-persistent-app-tests.log`. New tests cover explicit mode precedence,
profile rejection for Production/other containers/nondevelopment/malformed data, and a
remote-change hint causing a fresh imported-history read without creating Health work.
They also cover observer idempotence/stop, foreground refresh and marked-row exclusion.
These tests use cloud-disabled stores, synthetic profiles and fake Health. They establish
neither server schema acceptance nor actual app push delivery. Full app SDK typecheck
is logged in `/tmp/watered-176-persistent-app-typecheck.log`; existing logger warning remains.

Automatic refresh uses native remote-store/completed-import hints and foreground fallback.
Fresh read failures retain the previous display. Deletion targets are also fetched freshly,
so a delayed SwiftUI query cannot turn an imported-row deletion into a no-op. Persistent
fake Health stores jobs/consent, not actual Health samples. No production schema, migration,
real Health ownership or account-switch behavior is claimed. Full diff/whitespace reviewed;
no hosted CI or physical persistent-mode check yet, no commit, PR or merge.


## Simplified existing-container app integration — 9 December 2026

Frank agreed to use the existing Development container and stop preserving every synthetic
fixture. Removed the proposed second-container entitlement and custom profile parser/gate,
including its parser-specific tests. No portal setup is required for a previously valid
Development build. Persistent app mode now explicitly selects the existing container;
prior cloud fixtures may import into ordinary editable app history. No automatic reset or
bulk deletion was added. The separate local app replica leaves original personal history
and previous local diagnostic files intact; no personal-history migration is claimed.

The existing retained-marker boundary, incomplete-replica recovery, fake Health selection,
cloud-disabled persistent Health jobs and widget opt-out remain. Imports cannot create
Health work and missing history cannot authorize cleanup. Automatic import/foreground
refresh remains wired to actual iPhone screens. Device upload/import/relaunch checks are
still pending. No PR or merge, production promotion or actual Health I/O.

Verification for the simplified tree: 41 local macOS tests in five suites passed
(`/tmp/watered-176-existing-container-tests.log`), one fewer because the removed profile
parser test is no longer applicable. Xcode 27.2 (27B52), macOS 27.2.1 (26B131); no simulator
suite, app launch, cloud or Health operation was run. Full app SDK source typecheck is
logged at `/tmp/watered-176-existing-container-typecheck.log`. Diff review confirmed no
second-container identifier/profile parser remains in code, current setup docs or Debug
entitlements. Existing logger actor-isolation warning remains outside this change.

## Actual iPhone Development sync — 9 December 2026

Frank verified the persistent app mode on device using the existing Development
private database. The floating Development cloud notice below Today was visually accepted.

- A 375 ml still water logged through Add Drink appeared in CloudKit with a matching
  timestamp. Setting its deletion marker in Console reduced Today by 375 ml while
  Watered stayed foregrounded.
- A 425 ml drink uploaded, then deletion in Stats reduced Today by 425 ml. The same
  cloud row remained with its deletion marker set.
- After relaunch, both drinks stayed hidden in Stats and excluded from Today.
- Multiple drinks synced in both directions. With fake Health enabled, incoming
  drinks produced no new completed fake exports.

These user-reported checks cover the Development app path with synthetic data.
Exact installed builds, device models and OS versions were not recaptured. No
fresh-install migration, Watch product route, account change or real Health check
was performed. Review covered the full focused diff. The existing 41 local tests
and full iPhone app source typecheck cover the persistence change. The full source
typecheck also passed after the announcement change with the existing logger warning.

## Synthetic local history migration — 9 December 2026

The Debug migration mode stages a separate cloud-disabled copy before opening
it for Development sync. It keeps the synthetic local source and publishes
the staged directory once, so relaunch does not repeat the copy. The copy
uses raw history records and leaves Health consent and jobs in local storage.

On the working tree based on 11ce61d, 43 focused tests passed in five suites
using Xcode 27.2 (27B52) and macOS 27.2.1 (26B131). The disk test verifies
rollback, source and marker preservation, reopening, refusal to copy again
into populated history, and no fake Health work. The iPhone SDK source typecheck
passed with the existing logger warning.

On device, Frank confirmed that the 451 ml Synthetic migration water appeared in
Stats and the existing Development private database. After a full relaunch, the
same UUID appeared exactly once and fake Health showed no new export. This was
the Debug synthetic migration path. Existing-install migration, interruption
during app startup and overlap with real local history are tracked in #226.
The installed build identifier, device model and OS version were not recorded.

## Populated existing-install migration rehearsal (#226)

The rehearsal opens separate on-disk SwiftData stores with CloudKit disabled.
The source has local drinks, settings, goal history, Health consent, a pending
retry with frozen data and an acknowledged upload. The destination represents
a replica with overlapping and independently logged UUIDs already present.

The two interruption cases stop immediately before and immediately after the
history commit. Reopening and retrying produces five distinct drink UUIDs,
retains deletion markers from either side, and leaves the original source
history and Health store available. For an overlapping UUID the destination
keeps its captured facts, and a local deletion marker fills an absent marker.
Destination settings take precedence and missing goal changes are copied.
The same Health container is carried forward, including its original consent,
retry payload, attempts, backoff and acknowledgement.

44 focused macOS tests passed in five suites on the working tree over b87a27a
using Xcode 27.2 (27B52) and macOS 27.2.1 (26B131). These tests model the
interruption boundaries and preloaded replica state. CloudKit import can lag
behind startup, so a present-row merge alone cannot prevent duplication when a
matching UUID arrives later. Account and delayed-import handling remain gates
for connecting this entry point to personal app startup. No device cloud or
real Health verification was performed for this rehearsal.

### Late matching records after startup

The shared-history reader groups records by drink UUID. Any persisted deletion
marker hides the logical drink immediately, including before the next write.
Import and foreground reconciliation copy a marker onto unmarked copies and
retain physical records and captured facts. A visible UUID contributes one drink,
using the latest updated timestamp when copies differ. The Health worker checks
all matching rows for a marker, including when an upload acknowledgement returns.

The synthetic late-arrival test inserts a second physical row after migration
startup. Both directions passed: a late active copy after local deletion and a
late deletion marker after a local active copy. A second active UUID remains
visible once. Repeated recovery and rerunning migration preserve the result.
An existing acknowledged export produces one fake cleanup, an unrelated pending
arrival job remains intact, and no new fake export runs. The 45-test focused
macOS suite passed on the working tree over b87a27a, Xcode 27.2 (27B52) and macOS
27.2.1 (26B131). Physical CloudKit convergence and account isolation remain
pending. Personal migration stays disabled.

### iPhone Air late-arrival check — 11 December 2026

Frank ran the Debug synthetic migration mode on iPhone Air with a fresh UUID
for the 451 ml fixture. The Development private database started with one
unmarked record. The active sender added a second record with the same UUID
and a distinct CloudKit record name. The receiver stayed at one row while
Watered remained open. After briefly backgrounding and reopening without
termination, the receiver showed two physical rows, both unmarked, and Stats
showed one drink.

The marked sender added a third CloudKit record with the same UUID, a distinct
record name and a deletion timestamp. The receiver stayed at two unmarked
rows until another background and foreground cycle. It then showed three
marked rows. Stats hid the drink before termination and kept it hidden after
a full relaunch. CloudKit subsequently showed all three records marked.

This verifies logical deduplication, deletion propagation and relaunch
persistence for the Air fixture after foreground recovery. Continuous
foreground delivery was not demonstrated. Existing Health-job preservation
and cleanup were verified in isolated tests with fake Health. The Air sequence
did not seed or check an existing Health job. The installed build and OS
version were not recorded. Personal migration remains disabled.

The 46-test focused macOS suite and iPhone SDK source typecheck passed for
the sender and receiver changes on Xcode 27.2 (27B52). The typecheck emitted
the existing logger warning.

### Existing-install startup rehearsal on iPhone Air

Frank ran the Debug rehearsal with the one-shot post-commit interruption enabled.
Xcode stopped after history committed. Relaunch with both flags showed the
Migration rehearsal card, one 463 ml overlapping drink, one 487 ml local-only
drink and the original pending water retry.

A new 390 ml drink saved through Add Drink while the original retry remained
pending. Fake Health then showed one pending retry and one completed export
for the new drink. Retry Now was left untouched. In the Development private
database, each of the three drinks had exactly one record and a matching
timestamp. A further relaunch did not stop in Xcode and preserved all three
Stats entries and both Health statuses.

The 48-test focused macOS run on the working tree over d5b9766 also checked
startup receipt recovery, original-store preservation, and the retained retry
identity, payload, deadline and attempt count. The iPhone SDK source typecheck
passed with the existing logger warning. Exact installed build, Air model
identifier and OS version were not captured. The overlap was seeded locally
before opening the replica for Development sync. This rehearsal did not
exercise personal migration, account isolation or logging during an observed
pending import.

### Pre-existing marked overlap and offline logging on iPhone Air — 12 December 2026

Frank confirmed the marked 619 ml record existed in the Development private
database before starting the receiver. The Air started in Delayed import
rehearsal with Wi-Fi and cellular reported off. The first Stats check showed
619 ml and 647 ml once each. The 619 ml entry was no longer visible on a later
check before Wi-Fi was intentionally re-enabled. The exact disappearance time
and import trigger were not captured.

A new 600 ml still water saved offline and appeared once in Stats. After Wi-Fi
was re-enabled with cellular off, it appeared once in Development CloudKit with
the matching UUID. It stayed visible exactly once after a full app relaunch.
Fake Health showed one pending water retry and one completed export. Retry Now
was left untouched. Re-querying the original 619 ml UUID showed two CloudKit
records with deletion markers on both.

This verifies offline logging, upload after reconnect, relaunch persistence,
retained fake Health work and eventual marker propagation in the synthetic
rehearsal. It does not establish the foreground import timing or prove that
the marker was still pending at the instant of the offline save. The isolated
test controls that ordering and verifies that the overlap creates no export.
49 focused macOS tests passed on the working tree over a581002, and the iPhone
SDK source typecheck passed with the existing logger warning. Exact installed
Air build and OS version were not recorded. Personal migration remains disabled.
