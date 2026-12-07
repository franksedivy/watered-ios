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
checks are recorded in [Testing](../../TESTING.md#isolated-cloudkit-diagnostic-fixture-176-210).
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
