# Testing

Testing guidance agreed on 6 November 2026. Runner behaviour and test-plan exclusions describe the inspected configuration, not a claim that tests currently pass.

## Choose checks for the change

| Change | Useful evidence |
| --- | --- |
| Copy or documentation | Diff review, local link check and whitespace check |
| Hydration, units or catalogue rules | Focused domain tests for changed behaviour and edge cases |
| Persistence or snapshots | Round-trip mapping, saved-fact preservation, failure rollback and no false success state |
| Profile settings | Changed/unchanged goals, commit on dismissal, unit independence and failure handling |
| Add Drink or history UI | Relevant UI tests plus visual/device review of affected interactions |
| CI helper/configuration | Local stub-based helper checks plus a hosted run |
| Release candidate | Configured unit/UI plan and documented manual/device checks for the candidate revision |

Domain tests use Swift Testing; UI tests use XCTest. Prefer observable behaviours over tests that mirror implementation. Use deterministic dates, identities and synthetic catalogue fixtures where relevant.

## Running and inspecting tests

### Retained marker: reverse arrival, tenth fixture (#176)

Use existing marker-writer/fake-receiver stores, new UUID
`17600000-0000-0000-0000-000000000010`. Preserve fixtures one through nine.
No Health job is seeded for ten. The eighth scenario remains unchanged.

1. Rebuild both Development apps. Open fake Health receiver on iPhone and marker
   writer on Watch. **Create tenth fixture — setup only** on iPhone. Check original
   exactly once/marker absent on both, and confirm matching `CD_id` with empty
   `CD_deletedAt` in Development private CloudKit.
2. Disable iPhone Wi-Fi, cellular and Bluetooth in Settings; keep Watch on Wi-Fi.
3. On offline iPhone, **Mark tenth fixture deleted**. Relaunch/reopen/check: marker
   retained, original timestamp. Leave iPhone offline.
4. Watch **Save tenth-fixture edit**; check edited exactly once/marker absent. Confirm
   cloud `CD_updatedAt` = 14 November 2023 22:21:40 UTC (1700000500), with marker
   still empty, before reconnecting iPhone. This establishes edit-first server arrival.
5. Enable only iPhone Wi-Fi. Check both devices and cloud for the marker plus edited
   timestamp, exactly one row. Expected `CD_deletedAt` = 14 November 2023 22:20:00 UTC
   (1700000400). Do not repair or recreate unexpected outcomes.
6. Relaunch/reopen both; verify the combined state persists and compare cloud again.
   Record timing if measured. A local edit alone or a framework event is not cloud proof.

The ninth run is unresolved and preserved read-only. Use only tenth actions; do not
reset or repair ninth. Same fixed dates as eight/nine, distinct identity. This is a timestamp-only edit-first
ordering, not a general conflict policy, arbitrary full-record write or marker-compaction test.

### Retained deletion marker versus stale edit (#176)

Use the existing isolated marker-writer/fake-receiver stores, but new UUID
`17600000-0000-0000-0000-000000000008`. No Health job is seeded for eight.
Do not recreate or modify fixtures one through seven.

1. Rebuild both Development apps. Open **Open fake Health receiver** on iPhone and
   **Open marker writer** on Watch. On iPhone, **Create eighth fixture — setup only**.
   **Check eighth fixture locally** on both must show original exactly once, marker absent.
   Confirm its `CD_id` in the Development private Core Data zone.
2. Disable Watch Wi-Fi and cellular; disable iPhone Bluetooth to prevent a phone relay.
   Keep iPhone on Wi-Fi. Leave Watch's original untouched.
3. On iPhone, **Mark eighth fixture deleted**. Relaunch/reopen and check marker retained,
   original timestamp. Confirm the cloud row remains with `CD_deletedAt` =
   14 November 2023 22:20:00 UTC (1700000400) before editing Watch.
4. With Watch still offline, **Save stale eighth-fixture edit**. Expect edited exactly
   once, marker absent locally. Relaunch/reopen Watch and confirm that state persists.
   This edits only `updatedAt` to 14 November 2023 22:21:40 UTC (1700000500).
5. Enable Watch Wi-Fi, keeping iPhone Bluetooth off. Check both devices and cloud.
   Record whether the marker is retained with original or edited timestamp, remains
   missing, or an unexpected/duplicate state appears. Do not repair the outcome.
6. After convergence, relaunch/reopen both and recheck. A merged row with the exact marker
   and edited timestamp on both and in cloud establishes delivery of both fields. A
   retained marker with original timestamp requires further evidence that Watch's edit
   actually uploaded; marker absence after confirmed deletion remains unresolved/possible
   resurrection. Record latency if measured, rather than treating a timeout as a verdict.

This probes a timestamp-only stale edit after the marker reached cloud, not full-record
replacement, arbitrary content edits, marker compaction or all conflict orderings.


### Durable marker and arrival wake-up diagnostic (#176, #215, #177)

Use Development-signed builds and the new **Durable deletion and arrival** section.
This opens `CloudKitHealthDiagnostic-v1/history.store`, separate from earlier diagnostic
stores. Watch writes fixtures; iPhone opens local `.none` fake-Health jobs and an atomic
JSON call-receipt file. No Apple Health client or permissions are used. The shared private
cloud zone can import older fixtures, but this diagnostic changes only UUIDs ending
`0006` and `0007`. Never recreate these identities to repeat the proof after deletion.

1. Rebuild both apps. On Watch, **Open marker writer**, then **Create sixth fixture**.
   On iPhone, **Open fake Health receiver**. Wait for sixth “original present”. Confirm
   `CD_id` ending `0006` in the Development private Core Data zone.
2. On iPhone, **Seed sixth prior acknowledgement** once. Expect job `succeeded`, fake
   deletes `0`. This explicitly models a prior local export, not eligibility from import.
3. Disconnect iPhone. On Watch, **Mark sixth fixture deleted**. Confirm the same cloud
   record remains, with `CD_deletedAt` = 14 November 2023 22:18:20 UTC (1700000300).
   This is a retained row, unlike the fourth/fifth physical-deletion probes.
4. Reconnect iPhone and keep the diagnostic foreground. Use **Inspect fake Health state**
   (read-only), not **Reconcile**, to observe automatic wake-up. Expected sixth:
   marker present, job none, fake deletes `1`. A notification alone is not a pass.
5. Relaunch iPhone, reopen the fake receiver and inspect again: marker retained, job none,
   fake deletes still `1`. Record automatic wake-up separately from foreground/reopen
   fallback. **Reconcile fake Health now** is a manual fallback, not notification proof.
6. Before creating the seventh anywhere, on iPhone **Seed seventh waiting local job**.
   Expect seventh absent, job `awaitingDrink`, fake saves `0`. Relaunch/reopen and confirm
   it still waits. A prior cloud copy invalidates this initial-absence precondition.
7. On Watch, **Create seventh arrival fixture**. Confirm cloud `CD_id` ending `0007`.
   Without manual reconciliation, expect iPhone seventh present, job `succeeded`, fake
   saves `1`. Relaunch/reopen and confirm the count remains `1`.

Observer hints are process-wide; each pass validates persisted fixture facts before
running the isolated worker. Counts are durable fake call counts, not Health samples or
exactly-once crash guarantees: termination after receipt persistence but before the job
acknowledgement can legitimately produce a retry and a higher count. No resets are offered.
Local tests also cover imports without a seeded job, invalid-marker rejection and a
missed notification followed by restart. Account changes and marker compaction remain out
of scope; do not connect personal stores.


### Health import and deletion-cleanup boundary (#176, #215, #177)

`SeparatedHealthWorkerTests` uses cloud-disabled synthetic stores and a fake Health
client to check imported-row non-eligibility, consent changes without backfill,
history removal during upload, and durable cleanup after reopen/authorization failure.
Run alongside `SeparatedDrinkSaveTests` and `SeparatedDrinkDeletionTests` in hosted
unit CI. No personal Health data or device fixture reset is required.

The partial-import characterization test deliberately demonstrates the current hazard:
recovery assumes authoritative local history and interprets missing rows as deletion.
Its passing result does **not** authorize attaching the default Health processing to an incomplete
cloud replica. Explicit `.incompleteReplica` tests now cover missing-row deferral, delayed
arrival after restart, durable deletion markers during upload and cleanup retries.
This policy still needs real cloud deletion delivery and account isolation before integration. See [the evidence and limitations](review/176/development-cloudkit-evidence.md).
These tests model delivered history changes directly, not CloudKit delivery itself.


### Reverse arrival ordering: fifth fixture (#176, #210)

This is a new identity `17600000-0000-0000-0000-000000000005`. Do not recreate the
fourth fixture or change the original three. Use the same existing synthetic stores.

1. Rebuild both Development apps. Create the fifth fixture on iPhone once, then
   check that the original fifth fixture matches on both devices and in CloudKit.
2. Disconnect iPhone Wi-Fi/cellular/Bluetooth. Leave Watch online through its own Wi-Fi.
3. Delete the fifth fixture locally on the offline iPhone. Relaunch, reopen the same
   store, and check that it is still absent. Keep iPhone offline.
4. On Watch, save the fifth-fixture update. Verify its updated state locally and
   confirm the server row for the fifth `CD_id` has the changed `CD_updatedAt` before
   reconnecting iPhone. Expected original is 2023-11-14 22:13:22 UTC; updated is
   2023-11-14 22:14:22 UTC (1700000062). Check the stored field, not CloudKit metadata
   modification time. A successful export event alone is not this confirmation.
5. Reconnect only iPhone Wi-Fi. Keep both diagnostic stores open and observe events.
   Check the fifth fixture on both devices and in CloudKit. Record convergence or
   any return/error/timeout rather than deleting the row again to force the outcome.
6. Relaunch both and verify again. Confirm the original three still match, and the
   fourth remains absent. Record observation intervals and exact device/build details
   when available. Never use setup/create again after deletion during this sequence.

The native framework chooses the reconciliation outcome. Diagnostic code adds no
resolver, tombstone or forced sync. Unit tests use separate cloud-disabled containers
and validate local operations/identity isolation only. Frank reported successful physical
reverse-order convergence and relaunch checks on 7 December 2026; see
[recorded evidence](review/176/development-cloudkit-evidence.md). This does not establish Health cleanup or arbitrary offline conflict safety.

### Offline deletion versus stale-device update (#176, #210)

Use only the fourth synthetic UUID `17600000-0000-0000-0000-000000000004`.
The existing three fixture verifiers deliberately exclude it. No schema change,
reset, tombstone or custom sync engine is added. This probes native physical row
deletion without Health work, not the Health-retained `deletedAt` path.

1. Rebuild both Development-signed apps. On iPhone open the original synthetic store
   (or resume the existing receiver), then **Create fourth fixture — setup only** once.
   On Watch open the original synthetic store. **Check fourth fixture locally** must
   report the original matching exactly once on both. Confirm the fourth `CD_id`
   exists in the Development private Core Data zone before proceeding.
2. Isolate both devices from network/relay connectivity. Disable Watch Wi-Fi/cellular
   and ensure it cannot use the paired phone's connection (Bluetooth isolation or phone
   powered off when required). Record the actual connectivity configuration.
3. On the offline iPhone, **Delete fourth fixture**. Check local absence, relaunch,
   reopen the same store and check absence again. Do not recreate the fixture.
4. Reconnect only the iPhone. Keep Watch isolated. Query the same CloudKit zone/account
   until the previously observed fourth `CD_id` is absent. Record the observation and
   any timeout/error. Local absence alone is insufficient. Confirm the first three remain.
5. With Watch still isolated, confirm its original fourth row, then **Save stale
   fourth-fixture update**. This changes only `updatedAt` by a fixed 60 seconds on the
   existing row. It never inserts a missing row. Relaunch Watch, reopen, and confirm
   the updated fourth fixture is stored locally before reconnecting.
6. Reconnect Watch, keep both diagnostics open, then recheck the cloud and each device.
   Record whether the fourth row is absent, original, updated or invalid/duplicated.
   Any original or updated return after confirmed cloud deletion is a possible
   resurrection, not a successful test. Do not delete it again to conceal the outcome.
7. Relaunch both and repeat the checks, including **Verify all three fixtures** on
   the original stores (or **Verify restored and local drinks** on the receiver).
   Record observation times and duration; a finite observation cannot prove it will
   never reappear. Reverse arrival ordering and other stale devices remain untested.

The creation action is explicit setup only and can insert if missing; never use it
again after deletion during this run. A repeat experiment needs a separately agreed
new identity. The UI cannot verify network isolation or server convergence.
Cloud-disabled unit tests cover rollback, local deletion, missing-row update refusal,
durable timestamp editing and duplicate rejection. They do not model CloudKit conflict
resolution. The physical run initially showed unresolved convergence, then converged after successful
Watch events: the fourth row was absent in cloud and both devices, including after relaunch;
the original three still matched. See the recorded evidence for latency and coverage limits;
do not rerun setup with this identity.

Apple describes asynchronous propagation of deletions and stale views in
[Syncing a Core Data Store with CloudKit](https://developer.apple.com/documentation/coredata/syncing-a-core-data-store-with-cloudkit).
That guidance is not evidence that this delete-versus-update ordering is safe; this
experiment measures the native behavior before considering any app-owned strategy.

#### Observing unresolved convergence without data changes

Rebuild the Debug app and open the **existing** synthetic store (or resume the receiver).
The console should show `CloudKit diagnostic event observer active; process-wide events,
not fixture delivery proof.` before any subsequent setup/import/export event messages.
Observe while online, then use the existing local check button. Do not initialize the
schema again, recreate/delete the fourth fixture or save another stale update.

The observer uses [Apple's event notification](https://developer.apple.com/documentation/coredata/nspersistentcloudkitcontainer/eventchangednotification).
It records future start/completion events, classifies errors with fixed strings and
never logs raw payloads. A start event has no end date and must not be mistaken for a
failure just because `succeeded` is false. These are process-wide events, not guaranteed
SwiftData per-store attribution, fixture delivery acknowledgements or a force-sync API.
No event during an observation interval is inconclusive. Record the interval and local,
iPhone and server results separately. Partial error payloads and event history are omitted.

### Fresh synthetic receiver restoration (#176, #210)

Use a Development-signed build on one iPhone and the existing Watch diagnostic.
Do not uninstall the app, delete stores or initialize the schema again. The first
and offline fixtures must already exist in the Development private cloud.

1. Relaunch the iPhone app. Open **CloudKit check**, leaving **Open synthetic store**
   untouched. With networking available, tap **Start fresh restoration and save local drink**.
2. Record the status. The success status records that both restored fixtures were absent at the
   pre-save check. Import can advance during saving; this does not timestamp import completion. If import won the
   race, the UI says this attempt does not prove that ordering; do not reset to hide it.
3. Keep the screen open and tap **Verify restored and local drinks** until all three
   fixtures match exactly once. Record failures or a timeout rather than assuming success.
4. Relaunch, choose **Resume restoration store**, then verify again. Resume does not insert.
5. On Watch, open the original synthetic store and **Verify all three fixtures** to
   check that the iPhone-created entry also reaches the other device unchanged.

The receiver uses `CloudKitRestorationDiagnostic-v1/synthetic.store`; the original
`CloudKitDevelopmentDiagnostic-v1` store remains intact. Start reserves the receiver
once, even if opening fails. Resume and an explicit retry-save action permit recovery.
Run this fixed third identity from only one iPhone. Previous cloud copies affect repeat
runs; this is not a general multiwriter deduplication solution. The third fixture has
the first fixture's identical facts but its own UUID. Verification checks each expected
identity exactly once, including unknown/zero estimates and timestamps.

Cloud-disabled tests cover directory preservation, local-save ordering, delayed local
availability, reopen, and duplicate rejection. They do not simulate CloudKit transport.
Frank reported successful physical restoration, relaunch verification and reverse Watch
delivery on 7 December 2026; see [recorded evidence](review/176/development-cloudkit-evidence.md).
An isolated fresh store is not
proof of a full new-install migration, account changes, deletion safety or Health cleanup.
Native sync remains as described in [Apple's SwiftData guidance](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices).

### Isolated CloudKit diagnostic fixture (#176, #210)

Debug **CloudKit check** offers Watch-only **Save synthetic drink** and iPhone-only
**Verify received drink**, after explicitly opening the separate diagnostic store.
The fixed v1 UUID and timestamps allow comparison across relaunches. Verification
requires exactly one visible record with the original amount, source and complete
snapshot, including negative hydration, unknown caffeine and known-zero water.
A repeated local save checks the existing fixture rather than inserting another.
Use only one Watch writer; concurrent offline writers are not deduplicated here.
A prior matching fixture does not prove a new delivery. Do not reset cloud data to
repeat this test implicitly. Neither action uses the Health export coordinator.

On 7 December 2026, the uncommitted tree based on
`e3604e828495d03e1ce1530478d8cb9ae50bd9a7` passed three focused tests (including ten
parameterized corruption/duplicate cases) in `CloudKitDevelopmentDiagnosticTests`.
They cover disk reopening, repeated saves, injected failure/rollback/retry and
rejection of altered facts, deletion and duplicate identity. Actual sources were
copied into `/tmp/watered-176-fixture-tests`, with all test containers explicitly
cloud-disabled. Command: `swift test --package-path /tmp/watered-176-fixture-tests`;
log: `/tmp/watered-176-fixture-tests.log`. Environment: macOS 27.2.1 (26B131),
Xcode 27.2 (27B52). No live cloud action or simulator suite ran in these tests.

The diagnostic/model/view source set also passed `swiftc -typecheck -D DEBUG`
for arm64 iOS and watchOS simulators (SDK 27.2, deployment target 27.0).
These are focused compilation checks, not full app builds or hosted iOS execution.
At that checkpoint, physical save/import and phone-independent Watch delivery remained unverified.
Begin the device sequence by verifying the fixture is absent on iPhone, then
isolate the phone before the Watch save and record Watch connectivity. Check local
save/relaunch separately from eventual iPhone verification. A successful match alone
does not establish whether the phone provided a network path to the Watch.

In the subsequent 7 December guided device check, Frank confirmed the first fixture's
UUID in the Development private database while the iPhone remained powered off from
Watch save through the console query. After powering on the phone, its diagnostic
reported matching UUID, amount, timestamps and estimates. Watch relaunch then reported
the matching fixture already stored. This is user-reported physical evidence supported
by console screenshots/logs, not an automated device test. Exact installed builds and
OS versions for that sequence were not captured; cellular connectivity is not established.

The second fixture, UUID `17600000-0000-0000-0000-000000000002`, now has separate
**Save offline fixture** (Watch) and **Verify offline fixture** (iPhone) actions.
The first fixture and its facts remain unchanged. The second captures 375 ml, distinct
timestamps, unknown hydration, known-zero caffeine and 300 ml water. Both share the
existing diagnostic store/schema; no reset or schema initialization is needed.
Before the offline test, verify the second fixture is absent on iPhone. Save it with
Watch networking unavailable and iPhone off; relaunch while still offline and check
that repeating the save finds the existing fixture. Reconnect Watch, confirm the
second UUID in the Development private database while iPhone stays off, then restore
iPhone connectivity and verify both fixtures. Frank subsequently reported that entire
sequence passed, including both iPhone matches. See the
[device/build evidence and review](review/176/development-cloudkit-evidence.md) for
read-back model/OS/build details, evidence attribution and remaining limits.

The second-fixture tree (same base revision) passed five focused macOS tests,
including the original ten parameterized cases, on the same toolchain/environment.
New tests cover independent fixture selection, failed second save preserving the
first, retry, disk reopening, two-row identity preservation and altered second facts.
Command: `swift test --package-path /tmp/watered-176-fixture-tests`; log:
`/tmp/watered-176-offline-fixture-tests.log`. Focused iOS/watchOS Debug typechecking
and whitespace checks passed again. No simulator suite or live cloud operation ran.

The subsequent background-initialization correction passed eight focused macOS tests
in two suites, including cancellation and overlapping-operation guards, plus full
Debug iOS app/test and Watch compile-only builds. See the
[correction evidence](review/176/development-cloudkit-evidence.md#background-initialization-correction)
for commands, logs and limitations. Frank subsequently reported successful initialization
with the progress indicator visible and scrolling responsive on iPhone. The later trailing
indicator layout awaits visual review; prior cloud-delivery observations predate this correction.

For contributor-led local testing, open the shared `Watered` scheme in Xcode and use Product > Test or the test navigator for a focused selection. The selected runtime and toolchain should be recorded with the result.

Agent-run simulator suites default to hosted GitHub Actions. [Continuous Integration](Continuous-Integration.md) owns the pinned environment, execution limits, manual-run instructions and artifact retrieval. `Scripts/CI/run-ios-tests.sh` explicitly refuses local/self-hosted execution; do not bypass that guard.

The helper's stub-based checks are safe locally and do not run the app or a simulator:

```sh
bash Scripts/CI/test-run-ios-tests.sh
```

CI temporarily runs only `WateredTests`, as agreed on 9 November 2026. All UI tests
are excluded from hosted execution; they remain available locally. Reintroduce them
in focused increments as the app matures. A green CI check is a unit-suite pass,
not a full unit/UI-suite pass, and does not close unresolved UI issues (#155/#138).

The shared [test plan](../Watered/Watered.xctestplan) includes unit and UI targets but excludes `WateredUITestsLaunchTests`. The Stats UI test `testSavedImperialDrinkReformatsInMillilitres` is re-enabled with #104. As reviewed on 25 November 2026, #138 is deferred until after launch with hosted UI reliability unresolved; #155 remains open and deferred until hosted UI execution resumes. “Configured suite passed” must not imply excluded or skipped tests ran. New pushes cancel older runs on the same branch; report cancellation separately from a test failure.

The [#112 verification record](https://github.com/franksedivy/watered-ios/issues/112)
supersedes its earlier pending notes: the full local UI selection recorded 47 passes
and five failures on iPhone Air / iOS 27.0. All five repaired scenarios subsequently
passed across focused reruns on Xcode 27.2, with runner-kill interruptions recorded.
PR #178 merged as `f46a2115e5ac9a3de6ede29e3f170e51e1076385`, and #112 closed on
24 November. This is not one clean full-suite pass; local execution exceptions were
task-specific and do not change the agent runner guard. Historical implementation
checkpoints below retain their original evidence and are not current ticket status.

UI tests use `-uiTestingInMemory` with synthetic data. Debug failure hooks include `-uiTestingFailFirstDrinkSave` and `-uiTestingFailFirstDisplayUnitSave`, which require isolated storage. Release builds ignore test arguments. Do not use personal drink history or Health data for automated tests.

## Manual review menu

Select scenarios relevant to the change; use the full applicable set during release verification.

- Log a drink; confirm amount, preparation, Today totals and saved details agree. Relaunch to verify persistence using a disposable persistent store.
- Fail a save and retry: preserve the user's selection, prevent duplicate entries and avoid false success feedback.
- Repeat a supported recent drink; check fresh identity/time and current estimates. Check unsupported or retired definitions remain excluded from shortcuts while saved history stays readable.
- Restore a 500 ml unsaved coffee with decaf and three shots after switching Profile
  to US fl oz: the wheel shows 16.907 US fl oz, with preparation retained. Cycle units
  and return to ml; saving/repeating must still produce 500 ml. Choosing 16 US fl oz
  deliberately changes the amount to approximately 473.176 ml.
- Check fresh Add Drink forms in all three units, converted recent-menu labels, and
  failed drink/unit saves. Failed unit persistence must leave form/menu units unchanged.
  `AddDrinkVolumeSelectionTests` and `RecentDrinkOptionTests` cover all unit pairs;
  Add Drink UI suites cover the picker, preparation, saved amounts and long-press menu.
- Change display units and a Profile goal; dismiss and reopen. Verify unchanged goals do not add history, and failed persistence does not change applied values.
- Delete a drink; check history and totals. Exercise any delete-all flow only on disposable data with explicit confirmation.
- Check affected layouts with large Dynamic Type, VoiceOver, Reduce Motion, sheet dragging and relevant light/dark appearances.
- Check calendar-day boundaries and timezone-sensitive behaviour when changing date filtering.

For Add Drink prototype work under [#104](https://github.com/franksedivy/watered-ios/issues/104), reconcile UI tests with the agreed interaction before calling it release-ready. See [Add Drink interaction](Add-Drink-Category-Prototype.md) for the current behaviour and remaining manual checks.

## Report evidence precisely

Record revision, command or CI run, environment, checks included, result and untested areas in the PR. Separate build success, focused tests, configured suite results and manual device review. A skipped test, cancelled run or unavailable toolchain is not a pass. Once relevant checks pass, repeat only for new changes or unresolved concerns.

## Add Drink artwork presets (#161) — 24 November 2026

Reviewed the working tree on `feature/161-artwork-presets`, based on `f46a211`.
Debug simulator build passed with Xcode 27.2 (27B52), using
`xcodebuild -project Watered/Watered.xcodeproj -scheme Watered -configuration Debug
-sdk iphonesimulator -derivedDataPath /tmp/watered-161-build CODE_SIGNING_ALLOWED=NO build`.
The initial sandboxed build failed accessing simulator services; the permitted
retry passed. Log: `/tmp/watered-161-build.log`.

A standalone macOS Swift smoke check exercised the actual presentation enum
against all 60 bundled drink IDs, the unknown-ID default and 54/64/74 pt dimensions;
all passed. The initial source review also passed syntax parsing. Subsequently,
[hosted unit CI](https://github.com/franksedivy/watered-ios/actions/runs/45499864963)
passed 328 tests across 45 suites, including the artwork assignments and unknown-ID
fallback, at `8d0581528a9f2fc28fc6b6a3ac6fcec19ae7228e` on Xcode 27.1 / iPhone Air /
iOS 27.0. PR #179 merged as `da49a0e3fdd36e56195fba42adc2474a9ecf8c7c`.
No local simulator test suite ran for #161; hosted UI execution remained disabled.

Agent visual review used iPhone Air / iOS 27.0 with `-uiTestingInMemory`:
Espresso and ordinary coffee artwork retained their different scales and fixed
cells; Espresso and Sparkling wine selected correctly and exposed selected
accessibility traits. Sparkling wine at 64 pt remained comfortably inside its
selection border beside large artwork. Light/dark and one increased text-size
step were inspected; text size and light appearance were restored afterward.
No drink was saved or deleted. Largest accessibility sizes, spoken VoiceOver,
Reduce Motion and physical-device review remain outstanding. Frank accepted pending
daily-use manual review as non-blocking for #161 closure; its visual acceptance
criterion remains unchecked. Audit completion must not count those checks as passed.

## HealthKit authorization (#107)

`HealthAuthorizationTests` uses a fake system-store seam and synthetic states; it
checks the exact three-type write scope, empty read set, mixed grants, availability,
revocation refresh, sanitized failures, overlapping actions and independent local logging.
It never opens a personal Health store. No simulator test proves device provisioning.

Controlled-device checks remain required before closing #107:

1. Enable HealthKit for App ID `com.franksedivy.wateredapp-ios` in the developer account.
   The target uses manual signing and `Frank's Dev Profile` for team `A5EYYY25C3`;
   regenerate/install that profile with the HealthKit entitlement, and confirm the
   signed app and embedded profile both contain `com.apple.developer.healthkit`.
   This change does not alter account configuration or signing identities.
2. On a controlled iOS 27 device, launch and save a synthetic drink: no permission
   sheet; local saving succeeds. Inspect both Debug and Release usage descriptions.
3. Use Profile → Apple Health permissions → Review permissions (available in Debug
   and Release; sync opt-in remains #111). This calls `requestAuthorizationFromUserAction()`. Check the sheet
   contains only water, caffeine and alcohol writes, no reads, with the approved copy.
   Check all-denied and mixed grants; completion must not imply authorization.
   Review permissions checks fresh status: any not-requested type takes priority
   and starts authorization; otherwise decided permissions (allowed or denied) show
   instructions for changing permissions in Health without repeating the system
   request. Unavailable or unknown states show explanatory feedback without requesting.
4. Change grants in Health/Settings and return to Watered: per-type status refreshes
   without another prompt. Check restrictions where a controlled device supports them.
5. Record revision, device/iOS, signing evidence and each outcome. These steps are a
   plan, not completed device evidence. Sample writes and lifecycle tests belong to #112.

API references checked for this boundary: [authorization](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
and [capability configuration](https://developer.apple.com/documentation/xcode/configuring-healthkit-access).
Both usage descriptions are configured, as Apple instructs; the read description states
that Watered does not read Health data and the request read set is always empty.

### Device evidence — 22 November 2026

Frank performed these checks on an iPhone Air running iOS 27.2, using the working
checkout based on `fbb5e3f` plus the Debug Profile verification controls committed
with this record and the separate local marketing-version change to 0.5. Results
below are user-reported device observations, not agent-run UI tests.

- Xcode showed the HealthKit capability and both expected usage descriptions;
  Clinical Health Records and Background Delivery were unchecked. No signing errors
  were reported, and the app built, installed and launched successfully.
- Launch and local drink saving showed no permission prompt; the drink appeared in history.
- The explicit test action showed only Water, Caffeine and Alcoholic Beverages write
  permissions, with no read section.
- With all three denied, a repeated action showed no sheet; all three statuses were
  denied and the request error was nil. Another drink saved without prompting.
- Enabling only Water in Health refreshed Water to authorized while the other two
  stayed denied, without pressing the test button. Revoking Water refreshed it to denied.
- Enabling only Caffeine and Alcohol refreshed those two to authorized independently.
  Those states survived closing and reopening the app, with no prompt.
- Enabling all three refreshed all statuses to authorized. Repeating the explicit
  request showed no sheet, preserved all grants and reported no error.

Signing inspection followed the device checks, after checkpoint commit `e32efd8`.
Frank supplied command output from the existing `Debug-iphoneos/Watered.app` build;
the binary was not rebuilt or independently tied to a commit during this inspection.

- `codesign -d --entitlements :- <Watered.app>` showed
  `com.apple.developer.healthkit = true` in the signed app. Its application identifier
  was `A5EYYY25C3.com.franksedivy.wateredapp-ios` and team identifier was `A5EYYY25C3`.
- `security cms -D -i <Watered.app>/embedded.mobileprovision`, with its Entitlements
  dictionary extracted using `plutil`, showed HealthKit enabled and matching app/team
  identifiers. Both app and profile had `get-task-allow = true`, consistent with the
  inspected development build.
- The profile additionally permitted `com.apple.developer.healthkit.access` with
  `health-records` and `com.apple.developer.healthkit.background-delivery = true`.
  Neither entitlement appeared in the signed app. The broader profile permissions
  therefore do not establish that Watered enabled those capabilities.

These supplied outputs verify the HealthKit entitlement in both the signed Debug app
and its embedded provisioning profile. They are not Release signing evidence.

Still unverified: Release-build usage descriptions/behavior; device restrictions/unavailability;
accessibility review of the temporary controls. No Health samples were written by this
implementation. These observations do not close #107 or verify downstream export work.

Baseline automated evidence remains [286 unit tests on fbb5e3f](https://github.com/franksedivy/watered-ios/actions/runs/45018482759)
(Xcode 27.1, iPhone Air simulator/iOS 27.0), including HealthAuthorizationTests. That
run predates the Profile verification controls and excludes UI tests.

Permission-screen follow-up checks (not covered by the device evidence above):
verify the Profile navigation row and detail screen in both Debug and Release;
opening the detail screen emits only `apple_health_permissions_opened`, once per
screen visit, and tapping Review permissions emits only
`apple_health_permissions_review_tapped`, including when guidance is shown.
Returning from Health or dismissing guidance must not count as a new screen visit.
Neither event carries properties. Debug logs locally; Release uses NoOpAnalyticsClient.

## HealthKit sample mapping (#108)

`HealthSampleMappingTests` covers reviewed water/latte/beer/cocktail examples,
regular/decaf/zero shots, bounded alcohol, all volume units, unknown versus zero,
independent invalid quantities, invalid dates/volumes, all eight eligible-type sets,
frozen payload serialization and stable per-entry/type identity. Platform-boundary
assertions check HealthKit types, units, dates and manual/sync metadata without opening
a Health store. Corrupt payloads and unsupported policies fail construction.

These tests do not prove durable intent capture, scheduling, writes, deduplication or
physical-device behavior. Those remain #109/#112. No simulator suite is run locally.

## Durable Health export (#109)

`HealthExportTests` uses synthetic entries, temporary SwiftData stores and injected
clients. Coverage includes atomic entry/intent rollback, form/Recents analytics
isolation, duplicate local identity, independent results, disabled gaps, backdating,
permission restoration without backfill/prompts, due/manual retries, bounded jitter,
corrupt/invalid payloads, pre-I/O and post-I/O/pre-acknowledgement failures, frozen
recovery, concurrent triggers, disable/delete during suspended writes, deletion
rollback, disk reopening, acknowledged non-resend and sanitized platform errors.
The additive-entity test opens an existing drink-only store with the expanded schema;
it does not independently prove migration of every historical schema version.

No automated test writes into a real Health store or proves same-version platform
deduplication. Before accepting the duplicate-prevention criterion in #109/#112,
use disposable data on a controlled physical device and record revision/device/iOS:

1. Enable sync through the forthcoming #111 controls; verify independent sample
   quantities/dates/source and stable sync metadata for backdated new entries.
2. Repeat a frozen write with the same identity/version, including stopping after
   Health save but before local acknowledgement. Inspect actual sample counts.
3. Delete an acknowledged sample in Health and reopen/re-enable/retry: it must
   remain absent. Separately demonstrate the accepted unacknowledged-write limitation.
4. Verify denial/revocation, partial grants, disabled gaps and disable during I/O;
   local logging/dismissal and once-per-submission analytics must remain independent.
5. Complete #110/#111/#112 cleanup, status/copy, UI and device scenarios before
   treating optional export as release-ready. Retained delete intent is not cleanup.

### Debug-only device harness (#109, #112)

Profile → Developer Tools → **Verify HealthKit export** exposes the existing persisted switch and
Retry now, plus a local record inspector. New stores remain disabled; opening the
screen does not enable export, request permissions, or write samples. The switch
uses the normal creation-time policy and persists across launches/builds sharing
that store. Turn it off after verification. Disabling retains existing Health data.
The harness does not reset storage, delete Health data, backfill, or requeue sent work.
Its screen, intervention state and worker hooks are compiled only with `DEBUG`.
Release retains its existing executor and persisted preference behavior, without
these controls or failure/pause injection. The permission copy therefore makes no
blanket promise that an already-enabled shared store cannot export.

Two one-shot interventions support controlled testing:

- **Fail next upload before writing** throws a sanitized temporary failure before
  HealthKit I/O. Local logging/dismissal must succeed; pending work and backoff should
  appear in the inspector. Retry now must reuse the original payload and identity.
- **Pause next successful write before acknowledgement** suspends after the client
  reports success, with durable `inFlight`/possible-write state and the worker lock
  held. Failed attempts leave the pause armed. Resume records the ordinary outcome,
  including disable/deletion precedence. Stop with Xcode while paused, then relaunch
  to exercise recovery with the same identity/version. The in-memory intervention
  resets on relaunch; no test flag or altered payload is persisted.

Guide device checks one at a time. First record branch/revision, device and iOS,
install without deleting existing data, and confirm the screen is present with
exports disabled. Then use explicitly chosen disposable drinks and inspect Health:

1. Grant the chosen write types through the existing permissions screen; enable
   test exports. Log a new drink and compare Health with the frozen inspector values.
2. Arm simulated failure, log a drink, check normal dismissal/local persistence,
   then retry and inspect independent results. This is injected-failure evidence,
   not proof of every real platform failure.
3. Arm the acknowledgement pause and log one water-only test drink. Confirm Health
   has the sample while local state is `inFlight`. Stop using Xcode, relaunch and
   check exactly one sample remains, status is `succeeded`, attempts increased and
   sync version remains 1. Do not change the frozen record to force a retry.
4. Delete that acknowledged test sample directly in Health. Retry/relaunch must not
   recreate it. In a separate paused/unacknowledged test, deleting the test sample
   in Health before stopping/relaunching may recreate it: the accepted limitation.
5. Check partial grants/revocation and disable/re-enable with newly logged drinks;
   disabled gaps and newly granted types must not backfill. Disabling while paused
   must still allow the completed write's acknowledgement when resumed.

Record each observed result, not just a general pass. Keep #109 open until its
remaining device acceptance has evidence. #110 cleanup/purge/reset and #111 final
controls are separate; the harness is not their completion. Backdated-entry mapping
has synthetic coverage; the current Add Drink form has no date control, so this
harness does not claim a new device route for that #112 scenario.

## HealthKit deletion and reset (#110)

`HealthExportTests` exercises deletion before upload and during a suspended upload,
independent type outcomes, denied cleanup without permission prompts, retry/backoff,
retention across a disk reopen and years of simulated time, and recovery from commit
failure before I/O or before acknowledgement. A successful zero-match platform response
is accepted; the seam verifies quantity type plus app-source and sync-identity predicates.
These assertions do not establish real HealthKit ownership behavior.

Reset tests combine older failed cleanup, exported entries and never-started entries;
a failed transaction leaves all visible history intact. A successful reset preserves
older retry state, sync preference, profile settings and goal history. Identity validation
prevents malformed cleanup; damaged upload payloads do not prevent valid cleanup.
Confirmation coverage checks the selected entry state across switch changes: no Health
wording for never-eligible drinks, but eligible/possibly-written records retain it even
with exports off. Queued uploads can finish while the confirmation is open.

The Debug inspector now shows **Retained deleted drinks**, plus two cleanup interventions:
**Fail next cleanup before deleting** and **Pause next successful cleanup before acknowledgement**.
They use the ordinary worker, reset on relaunch, and are absent from Release. Resuming a
pause acknowledges the operation; stopping with Xcode leaves durable in-flight cleanup
for a constrained retry. A failed attempt leaves a successful-cleanup pause armed.

### Physical-device plan — outstanding

Guide one action at a time and record each observation with revision/device/iOS. Use
explicitly selected disposable drinks. Do not run bulk reset on personal history:
first establish that the entire selected visible history is disposable.

1. Launch the Debug build without reinstalling or clearing storage. Confirm exports
   remain off and the new cleanup controls/count are present. Record existing retained
   cleanup: launching this build may resume cleanup already requested in an older build.
2. With chosen grants and exports enabled, create a water-only drink and an unrelated
   Watered control drink. Add a distinct manual Health control sample (and, if available,
   identify an existing other-app control). Delete only the chosen Watered drink;
   verify local disappearance, its Health sample removed, controls unchanged and its
   retained details/records purged. Reopen to confirm no recreation.
3. Delete a never-exported drink with exports off. Verify immediate local removal with
   no cleanup intent and local-only confirmation wording. Separately delete an exported
   drink while exports are off; its confirmation must still explain Health cleanup;
   cleanup must still finish. Turning exports off alone must leave Health samples intact.
4. For a multi-type drink, revoke one relevant grant before local deletion. Verify
   permitted types clean independently, the blocked type/details remain after relaunch,
   Profile shows the approved wording, and no prompt appears. Restore the grant and
   verify cleanup/purge without another upload. Manual deletion in Health while blocked
   does not itself acknowledge cleanup.
5. Remove an acknowledged test sample directly in Health, then delete its Watered
   drink: successful zero-match cleanup must purge without recreating it.
6. Exercise injected cleanup failure, retry, and stop/relaunch after successful cleanup
   but before acknowledgement. Verify no false purge before acknowledgement and safe
   repeated cleanup afterward, with unrelated controls unchanged.
7. Pause a successful upload before acknowledgement, delete its drink in Watered,
   then resume. Verify the late result is cleaned, queued types never upload, and
   details purge only after cleanup. Repeat with stop/relaunch while deleted/paused.
8. Only with explicit confirmation that visible history is disposable, use Debug
   **Delete all drinks** with an existing blocked cleanup and mixed exported/pending
   drinks. Verify local history/totals/Recents disappear, settings/goal history and
   export preference stay intact, old/new blocked cleanup survives relaunch, and
   restoring grants finishes cleanup. Check all three sample types across these cases.
9. Turn test exports off. Record precise results and any remaining device/Release or
   accessibility limits. Keep #110 open until device acceptance is supported; #111
   production controls and #112's broader matrix remain separate.

## HealthKit Profile controls (#111)

`HealthExportStatusTests` covers independent upload outcomes, exclusion of cleanup,
paused/retry/sent wording and preference persistence failures without permission prompts.
`HealthSyncUITests` uses isolated in-memory storage and fake permissions/work for
opt-in, save failure, mixed/denied/restricted/unavailable states, pending/invalid/sent
status, retry, blocked cleanup and largest-text reachability. `-uiTestingHealth=…` is honored only with isolated Debug
storage; Release ignores it. These UI tests remain outside hosted unit-only selection.

Final-screen review still required on a controlled device:

- Profile → Sync with Apple Health: off by default, showing the switch and bottom Privacy & information
  row. Privacy & information contains the explanation/privacy text. Enabling reveals
  permissions and the Export status link; disabling hides those controls. Opening and toggling must not request authorization. Review permissions
  alone may request undecided types; completion never implies all types allowed.
- Decline, enable with mixed grants, disable, reopen and change permissions externally.
  Verify preference and permissions remain independent and local logging still works.
- Exercise pending, retryable failure, permission-blocked and invalid work. Check
  per-type counts, Retry now, sent acknowledgement wording and foreground refresh.
  Disabling pauses uploads while cleanup and its recovery feedback remain available.
- With the existing Debug failure hooks, verify cleanup feedback and that the reset
  confirmation still describes delayed Health removal independently of the switch.
- Check largest accessibility text sizes, VoiceOver reading order/control names,
  light/dark contrast and scroll access to all actions. Native controls and semantic
  colors are used; source inspection does not establish accessibility acceptance.
- Inspect Debug logs: the existing property-free permission-open/review actions and
  the approved property-free `apple_health_sync_enabled` after a committed off-to-on
  change; no events for failed saves, disabling, grants, quantities, statuses or retry. Verify Release
  discards events and omits Debug fixtures. Capture screenshots on the reviewed build.

These final controls require their own evidence; #109/#110 device observations do
not verify this screen. #112 retains the broader integration/device matrix. Published
policy, distribution privacy report and App Store answers remain release checks in
[HealthKit privacy review](HealthKit-Privacy.md).

### #111 iPhone evidence — 24 November 2026

Frank performed the following guided checks on **iPhone Air / iOS 27.2**, using
**feature/111-healthkit-profile at 270f73a** built and launched from Xcode without
clearing storage. These are user-reported observations, not automated assertions.

| Check | Observed result |
| --- | --- |
| Launch | Built and launched successfully; no permission prompt before interaction. |
| Existing state | Sync was on; Water, Caffeine and Alcoholic beverages each showed Allowed. This was an existing store, not a first-install/default-off test. |
| Disable | Turning sync off stayed off, without an error or permission prompt. |
| Reopen screen | Closing and reopening Profile → Sync with Apple Health still showed off. This verifies screen reopening, not process termination/relaunch. |
| Decided permission recovery | Review permissions showed Health-app guidance and no system authorization sheet. |
| External revocation | Frank turned Caffeine write permission off in Health and returned. Water and Alcoholic beverages remained Allowed, Caffeine showed Not allowed, and sync remained off. No prompt appeared. |
| Local logging while off | A disposable 250 ml Still Water saved and appeared in Today, without errors or prompts. |
| Re-enable with partial permission | Turning sync on stayed on; Caffeine remained Not allowed; no error or prompt appeared. |
| No backfill | Health Water data around the 250 ml entry's time had no matching Watered sample after re-enablement. |
| Eligible new entry | A new disposable 330 ml Still Water saved and appeared in Today without errors or prompts. |
| Acknowledgement presentation | Water showed “Sent to Apple Health: 16”, with no pending, blocked or error status. The cumulative count includes earlier exports; no before-count was recorded. |
| Actual new sample | Frank inspected the newest Health Water entry: 330 ml, matching log time, source Watered. This identifies the new entry independently of the cumulative count. |

The proposed 250 ml Latte check **was not performed**. The manual session paused in
favor of focused automated coverage at Frank's request. At the last reported state,
sync was **on**, Water/Alcohol allowed and Caffeine denied. No subsequent restoration
or deletion of either test drink has been reported. Do not change those settings or
remove data automatically.

Remaining device-specific #111 checks:

- First-time/undecided real authorization sheet from the final screen: exact three
  write-only types, readable explanation/usage text, and truthful results after denial
  or mixed choices. Earlier #107 harness evidence does not verify the final screen.
  Use a controlled fresh authorization state; do not reset personal data to obtain it.
- Hands-on VoiceOver reading order, spoken status updates, control names and focus;
  largest Dynamic Type layout and light/dark contrast. Automated accessibility labels
  and simulated sizes alone do not establish usable spoken interaction or contrast.
- Release build on the device: signing/usage descriptions, no Debug tools or fixture
  behavior, and the Release no-op analytics boundary. Debug device success is not
  Release verification.
- Device-managed restrictions/unavailability only where a controlled device supports
  them; fake-state tests cover the UI but not every real system restriction.

The real water write, permission refresh and no-backfill checks above need not be
repeated without a relevant change. Wider quantities, mixed-type writes, crash/retry
platform behavior and cleanup ownership remain #112's integration matrix, using
existing #109/#110 evidence rather than repeating it solely for the Profile screen.

### Focused local UI execution exception

On 24 November 2026 Frank explicitly requested adding and running #111's focused
UI tests locally while keeping UI tests disabled in CI. This authorizes the direct
Xcode test invocation below for this task; the hosted-runner script and its guard
are unchanged. It does not change the repository's default verification policy.

```sh
xcodebuild -project Watered/Watered.xcodeproj -scheme Watered \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=E832F1AD-5F46-4FA5-B30C-6684180978F0' \
  -derivedDataPath /tmp/watered-111-ui-build \
  -resultBundlePath /tmp/watered-111-ui.xcresult \
  -only-testing:WateredUITests/HealthSyncUITests \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
```

The destination is the local **iPhone Air / iOS 27.2** simulator, with **Xcode 27.2
(27B52)**. The result path must be new for each run. `DebugHealthUITestClient` is
constructed only for `-uiTestingInMemory` plus a named Health scenario. It seeds
synthetic work before execution and fakes platform responses; the production
preference, worker and cleanup transactions still execute. It cannot access Health.
The real phone's state and data are unaffected.

### #111 focused UI results — 24 November 2026

The final consolidated local run passed **9 tests, 0 failures**, in **397.499 seconds**,
using the environment/command above with result path
`/tmp/watered-111-ui-final.xcresult`. Log: `/tmp/watered-111-ui-final.log`.
Tested source: `270f73a` plus the UI-fixture/accessibility/test changes in the commit
containing this record. Subsequent edits before committing were comments/docs only.

Passed cases:

1. Denied permissions leave the independent sync preference editable and show recovery guidance.
2. Unavailable Health explains continued local logging.
3. Restricted authorization explains the error without enabling sync.
4. Mixed permissions remain truthful after request completion; the saved preference survives screen reopening.
5. A failed preference transaction preserves the choice and a later edit succeeds.
6. Retry updates the failed type while sent/invalid types remain independent.
7. Pending uploads stay paused with sync off, including Retry now, and send after enablement/retry.
8. Blocked cleanup resolves after fake permission restoration and retry while sync stays off.
9. The toggle, permission/retry controls and privacy text remain reachable at the largest accessibility text size; a screenshot is retained in the result bundle.

Earlier diagnostic runs had test-interaction/query failures: a labelled SwiftUI
switch needs its trailing control tapped; an apparently hittable Form button can be
behind navigation chrome; XCTest string queries have a 128-character limit. Those
were corrected in the shared UI helpers/queries. Cleanup implementation was not
changed. The final run includes all nine cases after those corrections.

An unsigned generic-device **Release build passed** on Xcode 27.2 with these app
changes (`/tmp/watered-111-ui-release.log`). Whitespace and local documentation-link
checks passed. The CI workflow, runner guard and test plan are unchanged; hosted CI
still selects only `WateredTests`. This local UI pass is not a full app suite,
physical-device authorization test, VoiceOver assessment or Release signing check.

### Sync enablement analytics (#111)

Frank approved the property-free `apple_health_sync_enabled` event on 24 November
2026 to measure enablement actions. `HealthExportStatusTests` verifies persistence
is visible before emission, no event on failed saves, one event on successful retry,
no duplicate for an already-on preference, and no disable event. Permissions do not
gate this event: app opt-in is distinct from authorization and successful export.
Profile supplies analytics explicitly; operational/harness calls default to no-op.
Debug logs locally and Release still discards events. This does not provide production
adoption reporting or a count of unique people without a separately approved provider.

### Simplified Apple Health layout — 24 November 2026

The main screen shows the sync toggle and a final Privacy & information navigation
row. Enabling reveals write permissions and an Export status link; that subpage owns
Water/Caffeine/Alcohol outcomes and Retry now. Allowed is green and Not allowed is
amber, with explicit text/accessibility values and light/dark colour variants.

Privacy & information contains sharing, retention, deletion and privacy explanations.
The information page uses plain scrollable text without permission controls.
Pending cleanup remains actionable on the main screen with sync off.
Preference-save/read errors remain actionable on the main screen. These navigation
changes do not change export eligibility, history, retry or deletion policy.

Focused UI tests cover hidden/revealed controls, both destinations, reopening,
retry and off-state cleanup on the main screen and the prose-only information page. Largest-text
coverage navigates all three screens. Earlier iPhone observations remain lifecycle
evidence, not visual acceptance of this revised layout.

### Plain information page and icon header — 24 November 2026

On the working tree based on `2d102a8`, the two affected UI checks passed
(2 tests, 0 failures, 82.857 seconds) on Xcode 27.2 / iPhone Air simulator /
iOS 27.2. Result: `/tmp/watered-111-info-icons.xcresult`.
They verify off-state cleanup on the main screen, absence of duplicate controls
on the information page, and largest-text scrolling through the prose.
The normal-size screenshot was reviewed with the Watered/Apple Health icon header.
The working tree also includes Frank's Profile navigation-label edit; the test
helper accepts both the previous and current labels. An initial run stopped at
the old label before entering the screen; the helper was corrected before the
passing runs. This is focused simulator evidence, not a new full-suite or device pass.

### Final user-reported manual review — 24 November 2026

After the information-page changes committed as `6cc660f`, Frank confirmed that
VoiceOver and appearance looked good, the first-time permission sheet looked good,
and the Release build on his iPhone was verified. The ongoing session used iPhone
Air / iOS 27.2; the installed binary was not independently tied to a commit.
These confirmations supersede the corresponding outstanding review notes above;
no additional detailed signing or log assertions are inferred.

Frank accepted real managed-device restrictions as an untested, non-blocking edge
case for #111. Fake restricted/unavailable UI coverage remains. #112's broader
integration matrix and release publication checks remain separate.

Review screenshots use synthetic simulator data:
- [Enabled sync screen](review/111/sync-enabled.png), captured at `2d102a8`.
- [Plain information page and icon header](review/111/privacy-information.png),
  captured from the source committed as `6cc660f`.

## Full UI suite — 28 November 2026

Frank confirmed this was the full configured UI suite at normal text size. An existing local result bundle was independently inspected on 28 November; no tests were rerun.

- Bundle: `~/Library/Developer/Xcode/DerivedData/Watered-aiadzohzpproclbzujkzytgsxpwr/Logs/Test/Test-Watered-2026.11.27_23-32-50-+0100.xcresult`. Inspection used a temporary copy, preserving the original.
- Result: **53 passed, zero failures, zero skipped within selection**, across nine UI test classes. No unit-test pass is inferred from this selection.
- Session: 27 November 23:32:50.423 to 28 November 00:09:53.942, Europe/Madrid. Frank’s console reports 2193.489 seconds of test execution; bundle session timing includes setup.
- Build: shared `Watered` scheme and `Watered` test plan, Debug simulator configuration, arm64. Build log identifies the iOS 27.2 SDK (24B8118); destination is the **iPhone Air simulator, iOS 27.0 (24A434)**. Host reports macOS 27.2.1 (26B131). SDK and runtime versions differ intentionally in this record.
- Frank confirmed the tested revision was `74fa375521b125507fca21579bf7feb01f5e3e27` and the run used normal text size. Git confirms that revision and merge `be2c4d9` have the same tree (`69b0033368905e0ea8b1f2d5dcc0999f487ac1b0`). The bundle identifies the usual checkout’s `Watered/Watered.xcodeproj`. The exact Xcode version remains unverified.
- Four runtime warnings report `_UIGravityWellEffectAnchorView` being added beneath `UIHostingController.view`; the run passed. This record makes no diagnosis of those warnings.

The shared plan excludes `WateredUITestsLaunchTests`; zero skipped within the selection does not include excluded tests. This pass does not establish larger-text layout, physical-device behaviour, real HealthKit writes, Release configuration or archive/privacy readiness. Earlier failed runs remain historical evidence; this pass does not establish their cause.

## Widget summary (#189)

`WidgetSummaryTests` covers app parity for empty/mixed/unknown/negative/zero/reached/
over-goal days; all display/goal unit pairs; committed settings without extra goal
history; captured facts without current catalogue definitions; 23/25-hour Madrid
DST days and half-open day boundaries; calendar/time-zone changes and clock rollback;
explicit null round trips; minimal keys, malformed/missing/unsupported fields,
arithmetic tolerance, invalid numbers and the inclusive 64 KiB boundary.

The boundary is pure: callers provide committed visible entries and applied settings.
Publication and file I/O have separate suites below.

## Widget publication and timelines (#191)

`WidgetPublicationTests` exercises the same coordinator transaction wrapper used by
the app shell with isolated in-memory SwiftData: form/Recents failure and success,
publication failure preserving local success/events, foreground and next-commit
retry, including a final protection-check failure after matching bytes are visible, unsaved context/draft isolation, applied goals/units, failed deletion,
single deletion and explicit synthetic reset, retained cleanup tombstones,
launch/crash-gap and missing-cache repair, rapid commits and delayed reconciliation,
coalesced reload requests, day/time-zone recalculation without timestamp changes,
and Today parity when older or current-day rows cannot be restored.
`WidgetTimelineTests` checks app-closed zero-progress rollover on 23/24/25-hour days,
saved goal/unit retention, reset of prior known/unknown hydration, subsequent days,
provider recreation from an older valid cache, current-day publication replacing zero,
strict app-reader expiry, and no widget cache writes. Missing/corrupt/invalid data,
changed calendar/time zone and future-clock metadata retain fallback. Tests also cover
no same-day expiry and isolated
placeholder/preview paths. Codec and storage tests cover malformed payloads and atomic replacement.
Storage tests inject protection checks. Physical attributes require device evidence.

These tests count reload requests, not actual widget rendering. Finished layouts,
links and visual review belong to #192. Physical-device midnight, time-zone,
protected-data, privacy redaction and delayed-refresh observations belong to #193.
No local simulator suite is required or authorized by these tests; use hosted unit CI.

## Widget layouts and navigation (#192)

`WidgetPresentationTests` covers reviewed values, clamping, unknown/unavailable
separation, saved units, locale and stale/time-zone fallback. `WidgetNavigationTests`
covers fresh and warm navigation state, open/dismissed drafts and original attribution,
Profile dismissal ordering, malformed URLs, cancellation, failed-save retry and exactly
one post-persistence success event. These are deterministic model/action checks, not
proof of OS URL delivery or real widget interaction.

The three WidgetKit previews each include in-progress, exceeded, unknown, empty,
negative and unavailable states. Review on Home Screen and Lock Screen in light/dark,
tinted/accented and increased-contrast appearances, plus the smallest supported iPhone
size and large text. Confirm VoiceOver reads progress/goal/remaining before Add Drink,
that no essential value clips, and that privacy redaction is honoured. Main taps must
select Today from cold launch and Stats; with an open form, Today must stay underneath
without changing selections. Medium Add Drink must resume an existing form, including
a failed save, without changing its original attribution. Check unavailable/unknown
links too. Broader device, unlock, placement and integration evidence belongs to #193.

## Debug Health recovery (#207)

Profile → Developer Tools → Health recovery is a manual exception for **previously
acknowledged exports**, not automatic backfill. Choose inclusive logged-date bounds
(the displayed time zone is captured when the view opens), preview, then confirm.
The default range is yesterday, not all history. Missing/deleted drinks, unacknowledged
work and invalid/unsupported payloads are excluded and counted. No catalogue values
are recalculated. Local drinks, sync preferences and acknowledgement rows are read-only.

Preview performs scoped Health lookups but no writes. Recovery acquires the Debug
worker gate, revalidates the committed selection, preflights every sample and rechecks
before each write. A matching existing sample is skipped; duplicate/conflicting
matches, missing write access, lock/background state or query errors stop recovery.
Only original type/identity/version/date/quantity are used. Cancellation stops between
operations; an in-flight write may finish. An interrupted or uncertain write can be
found by the next preview rather than forcing a second write. Results remain in the
screen until the next preview or navigation away; a terminated app has no durable
recovery report, so create a new preview after restarting.

Checks cover the current app source on this device. They do not prove global absence
under a different app identity or finished iCloud reconciliation. Recovery can restore
intentionally deleted samples and iCloud can propagate writes; let syncing finish
before using it. The tool neither prompts for permissions nor toggles sync nor deletes
Health samples. No personal payloads, raw errors or sample identifiers are logged.
The UI, selection, client, session and worker gate are all Debug-only; isolated
preview/UI-test clients cannot enable the real recovery Health boundary.

`HealthRecoveryTests` uses synthetic in-memory SwiftData and a fake Health boundary.
It covers preview/no-write, three-type mixed recovery and repeated runs, unrelated
controls, failed preflight, uncertain successful write/retry, cancellation, stale
selection during a query, busy-worker gating, final verification failure, sample
metadata validation and local-record/date-boundary exclusions. Compile/run evidence
must be recorded separately; test presence is not a pass. Use hosted unit CI, not
an old task's local-test exception.

Manual review on a **separately isolated synthetic Health store** should check date
selection/confirmation/cancellation, missing/existing mixes, permission/query failure,
background/lock handling, local history preservation, VoiceOver and large text. Confirm
Release has no recovery entry point or operational symbols. The one-off #206 signed
recovery evidence does not establish a pass for this reusable UI. Never use the now-
restored personal store for destructive verification. Tests of Health-UI deletion or
cross-device convergence need their own isolated setup and evidence.

## Watch Today sample slice (#211, #212; parent #210) — 4 December 2026

Run the shared **WateredWatch** scheme on a watchOS 27+ destination. The **Menu → Sample states**
entry selects Empty, Partial (11%), Goal reached, Over goal (130%), Unknown and
Negative. Add/list are temporary routes, with no saving or sync. The separate
Watch scheme is not embedded in the iPhone app yet. Physical installation/signing was subsequently reviewed on 5 December (below);
embedding/paired distribution through the iPhone app remains unverified. Debug launch arguments
`--watch-sample "Over goal"` can select a fixture for screenshots.

Evidence is for the uncommitted `feature/212-watch-today` working tree based on
`b0868ffbebafd221832c1084b54a4246a0e52bd7`, Xcode 27.2 (27B52):

- Debug `WateredWatch` build passed with watchOS Simulator SDK 27.2, signing off.
  Command: `xcodebuild -project Watered/Watered.xcodeproj -scheme WateredWatch
  -configuration Debug -sdk watchsimulator -derivedDataPath /tmp/watered-watch-build
  CODE_SIGNING_ALLOWED=NO build`.
- Debug `Watered` iPhone build passed with iOS Simulator SDK 27.2, signing off;
  same command with scheme `Watered`, SDK `iphonesimulator`, DerivedData
  `/tmp/watered-watch-phone-build`. Its normal allocator advances `BuildNumber.txt`;
  the pre-existing counter change was not reverted.
- Four `WatchTodayPresentationTests` passed on macOS using Swift Testing, in a
  temporary Swift package containing copies of the actual five domain/presentation
  source files and the repository test file. Tests cover hydration versus consumed
  liquid, 0/11/100/130%, unknown/negative/nonfinite values and goal-relative scales.
  This is focused macOS evidence, not the hosted iOS suite or a watchOS test suite.
- Initial sandboxed build/test attempts failed because compiler plugins/cache paths
  were unavailable; the permitted retries above passed.

Review captures use synthetic data on watchOS 27.2 simulators:
[40mm partial](review/212/40mm-partial.png) and
[49mm list placeholder](review/212/49mm-list-placeholder.png).
These establish rendered layouts, not final design acceptance or interaction coverage.
The simulator rejected `simctl ui ... content_size` as unsupported; larger-text
review remains outstanding. Also check sample selection and both placeholder routes,
spoken VoiceOver, Reduce Motion, inactive/Always On, smallest/largest device fit and
all sample states on device. No local simulator test suite ran. Hosted regression
CI, persistence, catalogue, iCloud, Health ownership and paired installation remain
outside this slice's verified outcome. Neither #211 nor #212 is fully complete.

### System corner-radius refinement — 4 December 2026

On the same uncommitted Watch branch and Xcode 27.2, temporary diagnostics in the
full-screen ruler's `GeometryReader` returned non-nil `concentricCornerRadii`:
SE 3 40mm / watchOS 27.2, 162 × 197pt, all corners 28pt; Ultra 4 49mm / watchOS
27.2, 211 × 257pt, all corners 57pt. The ruler now uses these supplied radii instead
of 22% of width. The temporary prints were removed. Missing/zero corner information
uses horizontal marks without dividing by zero. Physical-device rim fit remains
unverified; simulator values do not establish exact hardware contour matching.

### Isolated water-motion experiment — 4 December 2026

`WatchLiquidSurface` implements a removable, bottom-filling interpretation of the
supplied Depth demo: two overlapping waves and a 0.3-second level transition.
The final Debug Watch simulator build passed on Xcode 27.2 (27B52), SDK 27.2,
using the command above on the uncommitted branch. Two successive SE 3 40mm /
watchOS 27.2 captures showed changing wave contours at the same 11% level.
Target membership excludes this view from the iPhone target. Whitespace checks
passed. Crown-to-wave timing, Reduce Motion, menu/Always On pausing and physical
performance still need interaction/device review; those paths were inspected in
code, not reported as runtime passes. No simulator test suite ran.

### Directional water inertia — 4 December 2026

The isolated `WatchLiquidMotion` replaces the initial timed ease with level lag,
directional surge and damping. A stopped input settles flat and pauses the timeline.
The final Debug Watch simulator build passed on Xcode 27.2 (27B52), SDK 27.2,
on the uncommitted `feature/212-watch-today` tree based on `b0868ff`.
Five new deterministic motion tests passed on macOS using copied repository source
in the temporary Swift package: lag/settling, mirrored direction and reversal,
fast versus slow inputs, bounds with delayed frames, and reset without stale motion.
That package also ran the four existing presentation tests: nine passed total.
No watchOS/iOS simulator suite ran. Physical Crown feel, display performance and
runtime accessibility/lifecycle checks remain manual review, not inferred from tests.

### Waterline text mask — 4 December 2026

Debug Watch build passed on Xcode 27.2 (27B52), SDK 27.2, on the uncommitted Watch
branch. The SE 3 40mm / watchOS 27.2 screenshot with a temporary 55% fixture showed
the black percentage becoming white exactly at the waterline, with the goal and
submerged scale white. Only the Partial fixture's input was changed for that
capture (1155ml); it was restored to 231ml/11% afterward. The final source uses
one shared motion instance and the same foreground wave for water and text mask.
Overlay copies are noninteractive and accessibility-hidden. Whitespace checks
passed; moving-mask alignment during Crown reversal, spoken VoiceOver and physical
performance remain manual review. No model calculations changed or simulator suite ran.

### Centred system time — 4 December 2026

Debug Watch build passed on Xcode 27.2 (27B52), SDK 27.2. An SE 3 40mm /
watchOS 27.2 screenshot confirmed the system time centred between a clear leading
slot and the native trailing menu button, with no extra visible leading control.
The leading slot is noninteractive and accessibility-hidden. Other sizes and spoken
accessibility behaviour remain unverified for this toolbar refinement.

### Physical Series 10 review — 5 December 2026

Frank reported the signed build running on Series 10 Cellular / watchOS 27.2 and
accepted the requested layout, Crown/wave/masking, temporary routes and wrist-down/
wake checks. Pairing explicitly through Device Hub resolved discovery. Evidence and
remaining acceptance are recorded in [#211](https://github.com/franksedivy/watered-ios/issues/211#issuecomment-7438140744)
and [#212](https://github.com/franksedivy/watered-ios/issues/212#issuecomment-7438140961).
This supersedes the earlier physical-review gaps for those checks, not the outstanding
VoiceOver, larger text, Reduce Motion, complete state matrix or storage/sync checks.
The review used the uncommitted branch based on `b0868ff`; exact installed binary
source/build configuration was not independently captured. No new automated suite ran.

### Dynamic Type and contrast checkpoint — 5 December 2026

On `feature/212-watch-today`, based on `d73de6b`, the goal now uses a scaled metric,
the summary is top-aligned, and Add reserves bottom space. Standard sizes use a
non-scrolling summary; accessibility sizes retain a scroll container. Increase
Contrast darkens the water, strengthens the ruler and gives Add/menu opaque outlined
controls. Reduce Transparency uses opaque controls and a single opaque water layer.

The final Debug Watch simulator build passed on Xcode 27.2 (27B52), SDK 27.2, with
the command recorded above; log `/tmp/watered-watch-menu-build.log`. Whitespace
checks passed. Frank accepted the initial contrast treatment, then requested matching
menu styling. That final menu styling and the final top-position/large-text adjustment
remain pending visual/device verification; earlier screenshots exposed incorrect
placement and do not establish a pass. No new automated test suite ran. System-clock
colour/masking experiments are not part of this checkpoint.

### Watch display-unit presentation — 5 December 2026

Uncommitted changes based on `1e0a3d5` reuse `LiquidUnit` and `VolumeFormatter` in
Watch Today. Menu → Sample states → Sample iPhone unit exercises ml, US fl oz and
imperial fl oz without persisting preferences. The 2100ml goal, percentage and water
level remain unchanged by unit selection. The goal uses the shared formatter; the side
ruler uses compact litre labels for metric and ounce labels with the correct US or
imperial conversion. The original ruler typography and label width are preserved.
This is presentation verification, not evidence of iPhone-to-Watch preference sync.

Debug Watch simulator build passed on Xcode 27.2 (27B52), SDK 27.2, using the command
above (`/tmp/watered-watch-units-build.log`). Ten focused Swift Testing tests passed
in the temporary macOS package with copied presentation/domain sources, including
compact litre/ounce labels, converted ruler positions, shared goal formatting, unit-independent progress and
unknown/overflow cases (`/tmp/watered-watch-units-tests.log`). No simulator test suite
ran. Project plist and whitespace checks passed. Device review of ounce goal labels,
VoiceOver unit wording and all text sizes remains pending for this change.

### Right alignment and native glass — 5 December 2026

The same working-tree slice right-aligns progress/goal and gives Add native circular
glass, retaining the solid accessibility branch. Final Debug Watch simulator build
passed on Xcode 27.2 (27B52), SDK 27.2 (`/tmp/watered-watch-glass-build.log`). Frank
reported “Looks good” after the glass change and requested this checkpoint commit.
This is visual acceptance, not a new exhaustive accessibility/size matrix. The ten
focused tests above passed before these view-only refinements; no simulator suite ran.

### Storage ownership boundaries — 6 December 2026 (#175, #210)

`StorageModelOwnershipTests` checks the exact shared/local model membership,
Health exclusion, retention of the legacy combined schema and store location,
and cloud/App Group opt-out for disk and in-memory configurations. These are
configuration regressions, not split-store migration or CloudKit sync tests.

The uncommitted `feature/175-watch-storage-foundation` tree based on
`b211a0417ceb0fa7a01d730e72d195a8c241d0eb` passed compilation of the app and test
targets on Xcode 27.2 (27B52), iOS Simulator SDK 27.2, with signing disabled:

```sh
xcodebuild -project Watered/Watered.xcodeproj -scheme Watered \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/watered-175-boundaries \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

Result: `TEST BUILD SUCCEEDED`; log `/tmp/watered-175-boundaries-build.log`.
This compiled the three new tests but did not execute them. Hosted unit execution
remains pending; no local simulator suite or physical-device check ran. Existing
`WateredDebug.swift` actor-isolation warnings remain. Diff and new-file whitespace
checks passed. The build allocator advanced the existing build-number change;
no database, model fields, store URLs or entitlements were changed by this slice.

### Settings schema defaults — 6 December 2026 (#175, #210)

`AppSettingsStoreUpgradeTests` checks generated defaults for all six required
settings attributes, explicit first-run preferences for US/UK locales, and a real
disk upgrade from the previous settings definition. The fixture preserves a saved
80 imperial fl oz goal, separate US display units, creation/edit timestamps and
goal-history identity/facts, then saves a display-unit edit and reopens again.
It uses SwiftData's automatic opening with no custom migration plan or reset.

On the uncommitted tree based on `6305685524b12a4c3c118470ee3bef3339d6a493`,
three Swift Testing tests (including two locale cases) passed on macOS 27.2.1
(26B131), Xcode 27.2 (27B52). A temporary Swift package at
`/tmp/watered-175-settings-tests` compiled copies of the actual eight model/domain
source files and the repository test file, with no model stubs. Command:
`swift test --package-path /tmp/watered-175-settings-tests`; log
`/tmp/watered-175-settings-tests.log`. Only isolated synthetic stores were written.

This is focused macOS evidence, not iOS/watchOS runtime migration or CloudKit
validation. The fixture contains settings and goal history, not a complete
five-entity Health store or a split-store migration. Hosted iOS execution of these
new tests remains pending. No user data was deleted; no simulator suite ran locally.

The same tree also passed `build-for-testing` for the shared Watered scheme,
Debug, generic iOS Simulator destination, SDK 27.2, signing off, using
`/tmp/watered-175-boundaries` as DerivedData. Result: `TEST BUILD SUCCEEDED`;
log `/tmp/watered-175-settings-build.log`. This compiles the new iOS tests without
executing them. Diff/new-file whitespace checks passed.

### Duplicate settings resolution — 6 December 2026 (#175, #210)

`AppSettingsResolverTests` covers two first-run records, all six arrival orders of
restored/default/older records, equal-time concurrent edits, invalid records,
a local edit before restoration arrives, and rollback of the explicit-edit marker
on failed saving. Selection preserves one whole goal amount/unit pair and leaves
other records/history intact. `WidgetPublicationTests.duplicateSettingsMatchAppSelection`
checks that app loading and widget publication select the same restored record.
The disk upgrade fixture additionally verifies legacy settings acquire the
conservative `hasUserEdits = true` default.

On the uncommitted tree based on `466eca33fb65076f64fc4e4689d5c910c8dd5ad5`,
nine tests in two suites passed on macOS 27.2.1 (26B131), Xcode 27.2 (27B52),
using actual model, resolver, persistence and logging source copies in
`/tmp/watered-175-settings-tests` (no model/logging stubs). Command:
`swift test --package-path /tmp/watered-175-settings-tests`; log
`/tmp/watered-175-resolver-tests.log`. The widget integration test is outside that
focused package and requires hosted iOS execution. No simulator suite ran locally.

No custom migration plan, store reset or cloud sync was added. Old records cannot
reliably distinguish intentional choices from untouched defaults, so all legacy
records conservatively count as saved preferences. Concurrent explicit edits use
existing timestamps rather than a custom revision mechanism; clock skew and
same-record CloudKit field merging are not solved or verified by these tests.

Final app/test compilation passed with `build-for-testing`, Debug Watered scheme,
generic iOS Simulator destination, SDK 27.2 and signing disabled, using
`/tmp/watered-175-boundaries` as DerivedData. Log:
`/tmp/watered-175-resolver-build.log` (`TEST BUILD SUCCEEDED`). This includes
compilation, but not execution, of the widget integration test. Whitespace checks
passed; hosted iOS execution and device/sync behaviour remain unverified for this slice.

Frank reported the local settings smoke check looked good on 6 December: changing
goal/display units, reopening, Today/widget agreement and display-unit independence.
The installed build/device was not independently identified. This is user-reported
local acceptance, not duplicate-restoration or cross-device sync verification.

### Separate-store save recovery — 6 December 2026 (#175, #210)

`SeparatedDrinkSaveTests` uses separate history-only and Health-only disk stores,
explicitly cloud-disabled. Six cases cover failure before Health staging, failure
before the history commit, failed activation after durable history, failed recovery
and repeated recovery, disabled-consent/no-backfill, invalid/acknowledged state,
and rejection of pre-existing Health work with a reused entry ID. Reopening tests
release both containers before re-reading the same files. All data is synthetic;
the permission fake never writes to Health.

On the uncommitted tree based on `c9d3d9acdf5bc6352718a70833baf94d13ca818d`,
six tests passed on macOS 27.2.1 (26B131), Xcode 27.2 (27B52), using copies of
17 actual app source files and the repository test file in a temporary Swift package.
Command: `swift test --package-path /tmp/watered-175-health-save-tests`; log:
`/tmp/watered-175-health-save-tests.log`. An initial test compilation failure from
inferred nonthrowing closures was corrected with explicit throwing annotations.

These are injected failures around durable writes and container reopening, not an
OS-kill/device test or a simulated disk-full SQLite failure. Production submission,
worker startup, deletion recovery and store migration remain on the combined-store
path. This slice supplies the separate-store save boundary and recovery tests only;
no user database was moved or reset, and cloud sync remains disabled. Hosted iOS
execution, device interruption and full split-store integration remain unverified.

The final iOS app/test build passed on Xcode 27.2, iOS Simulator SDK 27.2,
with the shared Watered scheme, Debug, generic iOS Simulator destination,
`CODE_SIGNING_ALLOWED=NO build-for-testing` and DerivedData
`/tmp/watered-175-boundaries`. Log: `/tmp/watered-175-health-save-build.log`
(`TEST BUILD SUCCEEDED`). This compiles the tests without running a local simulator
suite. Diff and new-file whitespace checks passed.

### Storage Debug logging — 6 December 2026 (#175, #210)

Duplicate selection logs only when multiple settings records exist. Separate-store
saving logs staging, durable drink commit, activation/deferment, rejection and
recovery outcomes. Messages are fixed strings with no identifiers, values, payloads
or raw errors. Empty recovery is silent. Calls use the existing `wateredLog` function,
whose logging implementation is enclosed in `#if DEBUG`; Release discards messages.
This Release behaviour was checked in source, not through a new Release binary.

On the uncommitted tree based on `f253b3e22fc5c2c5bd03ac8598512b2e87010fcf`,
the existing actual-source macOS packages passed nine settings/upgrade tests and
six separate-store recovery tests (Xcode 27.2, macOS 27.2.1). Logs:
`/tmp/watered-175-settings-logs-tests.log` and
`/tmp/watered-175-health-logs-tests.log`. Diff/whitespace checks passed.
No simulator suite or new device check ran. Separate-store events remain confined
to that preparation path until production store wiring is implemented.

### Separate-store deletion recovery — 6 December 2026 (#175, #210)

`SeparatedDrinkDeletionTests` exercises separate cloud-disabled disk stores with
failures before the history marker, local cleanup commit and history purge. Fixtures
reopen both stores and retry recovery. Cases cover pending/blocked save intents,
possible writes (including an interrupted upload), already absent history, mixed
never-started/possibly-written jobs, repeated purge failure, and preservation of
pending/authorization-blocked/persisted-in-flight cleanup retries and acknowledgements.
Visible drinks remain untouched. No Health I/O occurs; payload bytes are synthetic.

This boundary requires no live worker request. Tests do not establish callback races,
physical process-kill/disk-full behaviour, CloudKit tombstones or production migration.
The combined-store app path remains active. Fixed Debug-only `wateredLog` messages
contain no IDs, drink/Health facts, payloads or raw errors; Release behaviour continues
to use the existing logger's compile-time guard.

On the uncommitted tree based on `006353f54813d9041f3bb6ec19820c5f77103eab`,
11 tests in the save/deletion suites passed on macOS 27.2.1 (26B131), Xcode 27.2
(27B52), including three checkpoint cases and three cleanup-state cases. The temporary
package uses actual source/test copies: `swift test --package-path
/tmp/watered-175-health-save-tests`; log `/tmp/watered-175-deletion-tests.log`.
The iOS app/test compile also passed: Debug Watered scheme, generic iOS Simulator,
SDK 27.2, signing off, `build-for-testing`, DerivedData `/tmp/watered-175-boundaries`;
log `/tmp/watered-175-deletion-build.log` (`TEST BUILD SUCCEEDED`). No simulator suite
ran locally. Whitespace checks passed; hosted iOS execution remains pending.

### Separate-store Health worker — 6 December 2026 (#175, #210)

`SeparatedHealthWorkerTests` attaches the existing coordinator to independent history
and Health containers. It covers startup recovery of frozen eligibility, recovery
failure preventing I/O, deletion during suspended upload (late success and uncertain
failure), coalesced worker calls/no overlapping I/O, cleanup with consent disabled,
upload acknowledgement failure and disk reopening, cleanup acknowledgement failure,
and a combined-store upload/deletion regression check. All I/O uses a recording fake;
Health sample construction does not open or write a Health store.

The worker's split attachment reads drinks from history and consent/jobs/acks from
local Health storage. It recovers before I/O and between passes. Its deletion entry
point hides history while a request is active, then waits for that callback before
cleanup recovery. Fixed Debug-only messages contain no identifiers, payloads or raw
errors. Production still uses `attach(to:)`; the current app database, store URLs,
entitlements and cloud-disabled configuration remain unchanged.

On the uncommitted tree based on `c06ec08f92be1403f7f48194b55f2ca4203917d1`,
17 tests across save, deletion and worker suites passed on macOS 27.2.1 (26B131),
Xcode 27.2 (27B52). Actual app/test sources were copied into the existing temporary
package, with the real coordinator, mapping/factory, logging and Debug harness
sources; only Health I/O is faked by the test client. Command:
`swift test --package-path /tmp/watered-175-health-save-tests`; log:
`/tmp/watered-175-worker-tests.log`.

The final Debug Watered `build-for-testing` passed with iOS Simulator SDK 27.2,
generic iOS Simulator destination, signing disabled and DerivedData
`/tmp/watered-175-boundaries`; log `/tmp/watered-175-worker-build.log`
(`TEST BUILD SUCCEEDED`). Diff/whitespace checks passed. No simulator suite ran
locally. Hosted iOS runtime tests, physical Health behaviour, process-kill recovery,
production store migration and CloudKit integration remain unverified for this slice.

### App separate-store wiring — 6 December 2026 (#175, #210)

Worker CI passed at `975e89658729e290a551833fa3e04a7c8aa52515` before app wiring:
[hosted run](https://github.com/franksedivy/watered-ios/actions/runs/47705141444).
The following evidence applies to the uncommitted app-wiring tree based on that revision.

`AppStoresTests` covers raw copying of all five record kinds, incomplete/hidden history,
duplicate settings, captured consent and Health retries; interruption after each store
save and before directory publication; retry from the retained original; no recopy on
later launches; incomplete published stores; and first installation. Debug cases check
recovery selection across both stores and preservation of isolated Health UI fixtures.
The separate-store widget publication test compiles with the iOS suite; it has not yet
executed in hosted CI.

The actual-source temporary macOS package passed 24 tests in four suites (copy, save,
deletion and worker), including parameterized interruption cases, on macOS 27.2.1
(26B131), Xcode 27.2 (27B52). Command: `swift test --package-path
/tmp/watered-175-health-save-tests`; log: `/tmp/watered-175-app-stores-tests.log`.
Debug Watered `build-for-testing` passed with iOS Simulator SDK 27.2, generic iOS
Simulator destination, signing disabled and DerivedData `/tmp/watered-175-boundaries`;
log: `/tmp/watered-175-app-stores-build.log`. Diff/whitespace checks passed. No local
simulator suite ran; these changes still need hosted iOS runtime coverage.

All exercised databases were synthetic. The next normal app launch performs the
one-time copy, retains the original database and uses the separate stores afterward.
Device review remains: confirm existing history, goal/units and Health status after
first launch and relaunch; log/relaunch/delete a drink; verify Health cleanup, widget
publication and Debug Health routes. Physical process-kill and disk-full behaviour
remain unverified. Cloud sync stays disabled; Watch persistence is separate work.

Frank reported the local Dev 15 checks above looked good on 6 December 2026 after
building this app-wiring tree: existing data/settings, relaunch, add/delete and widget
checks were requested. This is user-reported device acceptance; no individual logs,
OS version or exact installed build number were captured. Air verification and the
Debug recovery routes remain unconfirmed.

### Watch-local storage preparation — 6 December 2026 (#175, #210)

Frank also reported the Air checks looked good for the preceding iPhone app-store
split. Exact installed build/OS and individual logs were not supplied.

On the uncommitted tree based on `8affa2ebaad31d3edaeb87128ccf75bf430021e3`,
`WateredWatchTests/WatchLocalStoreTests.swift` covers local schema membership and
configuration, captured facts surviving disk reopening, failed insertion preserving
prior history, retry/duplicate rejection and opening errors without fallback/reset.
These tests belong to the existing iOS-hosted unit target, not a watchOS test runner.

The actual-source macOS package passed 28 tests in five suites, including four new
Watch storage tests, on macOS 27.2.1 (26B131), Xcode 27.2 (27B52):
`swift test --package-path /tmp/watered-175-health-save-tests`;
log `/tmp/watered-175-watch-tests.log`. The metadata-only probe was refreshed in
[the current schema evidence](review/175/schema-metadata-current.txt).

Compile-only checks passed with signing disabled: Debug `WateredWatch` generic
watchOS Simulator build (SDK 27.2, DerivedData `/tmp/watered-175-watch`, log
`/tmp/watered-175-watch-build.log`) and Debug `Watered` generic iOS Simulator
`build-for-testing` (SDK 27.2, DerivedData `/tmp/watered-175-boundaries`, log
`/tmp/watered-175-watch-ios-build.log`). Initial sandbox attempts lacked compiler
cache/Xcode service access; the permitted compile/test retries passed. No local
simulator suites ran, and no personal database was inspected.

Hosted iOS execution of these new tests remains pending. A physical Watch launch and
relaunch should keep Today unchanged and log `Watch local store opened; cloud disabled.`
in Debug. This establishes opening only: Today intentionally has no real save control.
Physical Watch save/restart, watchOS runtime metadata evidence, actual process-kill
failure recovery and CloudKit generated managed-object-model acceptance remain
unverified. Neither entitlements nor production/development cloud sync were enabled.

Frank reported the Watch check looked good on 6 December 2026 after the requested
launch/relaunch smoke check with Today unchanged. This is user-reported acceptance
of local opening and the existing screen, not physical save/restart coverage. Exact
installed revision/build, watchOS version and individual log output were not captured.

### Isolated Watch storage diagnostic — 6 December 2026 (#175, #210)

Debug builds expose **Menu → Storage check**. The diagnostic opens only
`Application Support/WatchStorageDiagnostic-v1/synthetic.store`; it never uses the
normal `WatchHistory` container. Both use the same cloud-disabled storage boundary.
Two fixed synthetic identities and captured facts permit read-back after a real
relaunch. Verification compares identity, amount/unit, timestamps, source, captured
snapshot and deletion state. Failure hides the success count and never resets data.
Reset is explicitly confirmed and deletes only diagnostic rows, not database files.

Device sequence:
1. Open Storage check; expect **Verified rows: 0** (or explicitly reset an old run).
2. Tap **Save baseline**; expect **1**. Force-quit/relaunch the app and reopen Storage
   check; expect **1** with verification success.
3. Tap **Simulate failed save**; expect rollback verified and **1**. Relaunch again;
   expect **1**, with the first row's facts intact.
4. Tap **Retry save**; expect **2**. Relaunch and verify **2**. Save/retry controls are
   disabled for the completed state, preventing additional rows.
5. Optionally confirm **Reset synthetic data**; expect **0**. Today remains sample-driven.

The injected error occurs immediately before the second row's commit; it proves
rollback and retry, not a physical process kill during a database write. No Health
export, catalogue lookup, sync, or real-history mutation occurs. Logs are fixed,
Debug-only messages without identifiers, payloads or raw errors. The menu, view and
diagnostic model are compiled out of Release.

On the uncommitted tree based on `c8853c009449a51158d4b4c9350f95b790d467a1`,
the actual-source macOS package passed 30 tests in six suites, including diagnostic
reopen/failure/retry/reset, altered-fact detection and adjacent-store preservation.
Environment: macOS 27.2.1 (26B131), Xcode 27.2 (27B52). Command:
`swift test --package-path /tmp/watered-175-health-save-tests`; log:
`/tmp/watered-175-diagnostic-tests.log`. The tests run in the iOS-hosted unit target
in CI; they are not watchOS runtime tests. Physical Watch diagnostic execution and
hosted execution of the new tests remain pending.

Compile-only verification passed for Debug and Release `WateredWatch` (generic watchOS
Simulator, SDK 27.2, signing off, DerivedData `/tmp/watered-175-watch`) and Debug
`Watered` `build-for-testing` (generic iOS Simulator, SDK 27.2, signing off, DerivedData
`/tmp/watered-175-boundaries`). Logs: `/tmp/watered-175-diagnostic-watch-build.log`,
`/tmp/watered-175-diagnostic-release-build.log`, `/tmp/watered-175-diagnostic-ios-build.log`.
The Release executable contained none of the diagnostic type, synthetic filename or
failure-button strings checked. Diff/whitespace checks passed. No local simulator
suite was executed. An initial non-Equatable amount comparison was corrected before
these passing checks.

Frank reported the diagnostic sequence looked good on the physical Watch on
6 December 2026 after the requested baseline save/relaunch, injected failure/relaunch
and retry/relaunch checks. This is user-reported acceptance; exact installed build,
watchOS version and individual logs were not captured. Optional reset was not
separately confirmed. Actual termination during a write remains outside this check.

### Generated Core Data inspection — 6 December 2026 (#175, #210)

[Runtime evidence and reproduction](review/175/core-data-model-inspection.md) records
metadata-only executables built from the actual shared models at `3df8e36` and run
on the already-booted iOS 27.2 and watchOS 27.2 simulators using Xcode 27.2. Both
returned zero and produced matching metadata: 3 entities, 33 attributes, required
defaults present, no unique constraints or relationships, and no Health entities.
No simulator test suite or app was launched; no persistent store or cloud connection
was opened. No application code changed, so existing suites were not repeated.
Whitespace and local evidence-link checks passed. Signed-device model inspection and
CloudKit server validation are not established by these simulator probes.

### Actual app shared-history routing, isolated Debug mode (#176)

Add `-debugSharedHistoryCheck` to the iPhone Debug scheme's Run arguments. This forces
in-memory history and local Health stores, selects the permission-granted fake client,
and disables widget publication. The Local test mode notice below Today identifies simulated Health
and the reset-on-launch lifetime. Release ignores the argument. Remove it to return to
the normal local app; never use personal data in this mode.

Use ordinary Add Drink, repeat and Stats deletion. In Profile → Apple Health, explicitly
enable export to exercise fake writes; grants alone do not enable export. Create a drink,
inspect Health status, delete it and check Today/Stats exclude it. Background/foreground
uses the same boundary-owned worker. `-uiTestingFailFirstDrinkSave` can additionally
exercise failure/retry through the actual submission path. Relaunch starts empty by design;
disk-restart safety is covered separately by the boundary's temporary-store tests.

UI regression cases `testSharedHistoryBoundaryCreatesAndDeletesThroughApp` and
`testSharedHistoryBoundaryFailedSaveAllowsSingleRetry` reuse existing app-flow assertions.
These cases are added but not yet executed; hosted default CI excludes UI tests. They do
not establish cloud delivery, Watch flow integration or real Health behavior.

### Persistent isolated app cloud mode (#176)

Use the existing `iCloud.com.franksedivy.wateredapp-ios` container with the current
Development-signed Debug build. No second container, profile refresh or custom profile
parser is needed. Existing cloud fixtures may appear in ordinary app history and are
now disposable test data by agreement; no bulk reset is performed automatically.

Run Debug with `-debugCloudHistoryCheck`; disable the prior memory/failure arguments for
clarity. The cloud flag takes precedence over memory mode. Look for the Development cloud notice below Today. `IsolatedAppCloudHistory-v1` retains history
and separate cloud-disabled fake Health jobs across relaunch. No copy, reset or fallback
from personal/existing diagnostic stores occurs. The original local database is retained; this mode does not migrate it. Widget publication remains off.

Validate ordinary Add Drink upload, relaunch persistence, then an incoming synthetic
record/update from a second Development client or Console in the existing Development container.
Today/Stats/Recents should refresh without reopening the store; imports must create no
Health jobs. Delete through Stats, confirm retained marker and hidden state after relaunch.
Import events are refresh hints, not delivery acknowledgements. No latency guarantee,
production promotion, account migration or real Health acceptance is implied.

### Synthetic local-to-cloud migration (#176)

Run the Development-signed iPhone app with `-debugCloudMigrationCheck`. Disable
the first-save failure argument for this check. On first launch the mode writes
one 451 ml **Synthetic migration water** drink to a dedicated cloud-disabled
source, stages a separate copy, then opens the copy for Development sync. It
retains the source. Ordinary personal history is outside this mode.

Find the drink in Stats, then verify its matching record in the Development
private database. Relaunch with the same flag and verify exactly one row in
Stats and one cloud record for that UUID. With fake Health enabled, verify no
export was created for the migrated drink. A successful local copy alone does
not verify that CloudKit exports a prepopulated store.

For the late-arrival check, rebuild with the same migration flag and confirm
the 451 ml drink still appears once. Under **Profile → Developer Tools**, tap
**Send active same-UUID copy**. Record the UUID and wait for the receiver
counter to report two physical rows with zero marked. If CloudKit shows both
records and the counter stalls, background and reopen the app without terminating. Confirm Stats still
shows one drink. Then send the marked copy and wait for the receiver to
report three marked rows. Use the same foreground recovery if needed. Stats
should hide the drink before and after relaunch. Re-query CloudKit and verify all
three records are marked. With fake Health
enabled, check imports create no completed export. The synthetic sender
does not seed an existing Health job. That cleanup path is covered by the
isolated late-arrival tests. Reopening a sender resumes its published store.

### Existing-install startup rehearsal (#226)

Run the Development-signed Debug iPhone app with
`-debugExistingInstallMigrationCheck` and `-debugInterruptExistingInstallMigration`.
This mode uses its own synthetic install directory, reuses its local fake Health
store and opens its history replica for Development sync only after startup
recovery. The overlapping UUID is seeded in the replica before migration.

The first run stops in Xcode immediately after committing history. Stop that
debug session and run with the same arguments. Expect **Migration rehearsal**
on Today and exactly one **463 ml Synthetic overlapping water** and one
**487 ml Synthetic local-only water** in Stats. Other Development fixtures may
import. In Profile → Apple Health, verify the existing water retry remains
pending. The fixture schedules it seven days after creation. Leave Retry Now
untouched for this check. Try one ordinary Add Drink save after relaunch.
The original synthetic split stores remain under
`SyntheticExistingInstallMigration-v1/original`. The interruption is one-shot
for that fixture directory.

### Pre-existing marked overlap and delayed import (#226)

1. Run the Development-signed Debug app online with
   `-debugPrepareMarkedStartupOverlap` enabled. The **Marked overlap prepared**
   screen shows the synthetic UUID. In the Development private database, verify
   one 619 ml record with that UUID and a nonempty `CD_deletedAt` before proceeding.
2. Stop the app. Disable the prepare flag and enable
   `-debugDelayedImportMigrationCheck`. Turn off Wi-Fi and cellular on the iPhone,
   then run again. In **Delayed import rehearsal**, Stats should show the local
   619 ml and 647 ml fixtures once each. The 619 ml entry is the local copy
   before the remote deletion marker is known. Log a still water with a recognizable amount while offline and verify Stats
   shows it once. The Air run used 600 ml.
3. Reconnect Wi-Fi. Check that the 619 ml overlap disappears when the marker
   imports and the 647 ml and new drink entries remain once each. If foreground
   delivery stalls, background and reopen the app and record that requirement.
4. In Profile → Apple Health, verify one pending retry for the local-only 647 ml
   drink and one completed fake export for the new drink. The overlap creates
   no export. Leave Retry Now untouched. Relaunch with the receiver flag and
   verify the same Stats entries and Health counts.

The prepare and receiver phases use separate synthetic stores in one dedicated
fixture directory. The receiver opens its own replica only after migration.
The prepare flag takes precedence if both flags are enabled, so disable it
before attempting the receiver phase.
