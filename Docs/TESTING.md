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

## Triage a delayed drink

Check the local history first. If the drink survived relaunch, avoid logging it again. For a missing peer entry, [compare paired consoles](#compare-paired-debug-consoles-269-279). For a missing Health sample, check the logging device’s opt-in and grant at creation, then its pending work. Inspect actual samples before retrying. For a deleted drink, [check the original installation](#owner-only-health-cleanup-293). Widget refresh can lag independently.

## Signed Health stall checks (#345)

Use signed Debug builds and synthetic drinks. Record the revision, installed build
and OS separately on iPhone and Watch. Note the iCloud environment and each device’s
original sync setting. Test one device at a time. Enabled sync can write real samples
and resume pending work. Use only a consenting test setup and restore settings afterwards.

On iPhone open **Profile → Apple Health**. On Watch open **Today’s Drinks → Apple Health**.
Capture both app consoles and a main-thread trace in Instruments during foregrounding
and logging. Use Time Profiler to inspect the main thread for synchronous HealthKit
waits. Thread labels describe individual log calls and cannot rule out a hang.

1. **Sync off.** Foreground the app, log two distinct drinks, navigate away and
   check history. Keep one off-state drink through re-enabling to check for backfill.
2. **Sync on.** Confirm the intended write grants and wait for permission refresh.
   Repeat with two synthetic drinks. Check Health for one sample per eligible type
   and none for the off-state drink. Verify the source device and original time.
3. **Controlled stall.** With sync enabled, tap **Pause next checks** under
   **Debug · Health checks**. Background and foreground the app without quitting.
   Wait for `Health test | Holding permission refresh`. The control suspends
   requests before the system lookup. It does not simulate a HealthKit error.
   Dismiss the screen, save a drink and look for `Health test | Holding worker access`.
   Save another, browse history and foreground again while held. On iPhone delete
   one new drink before resuming. Watch history has no local deletion action.
4. **Resume.** Return to Apple Health. Wait until both holds have lasted at least
   30 seconds, using the later console timestamp. The screen timer starts at the
   first hold. Tap **Resume checks**. Confirm that the retained drinks export once
   and the deleted drink never exports. Delete only the synthetic drinks on iPhone.
   For Watch-origin drinks confirm the deletion marker reaches Watch, then verify
   removal in Health. Relaunch both apps and check for duplicates or reappearing samples.

For each trial retain the two `Drink timing` lines and the hold/release timestamps.
They measure button-handler entry to local commit and commit to the feedback request.
Record visible feedback separately. These timings do not measure display rendering
or physical haptic delivery. Keep test traces private and report only non-personal evidence.
Use isolated stores for injected local failures. Never damage a device store to test rollback.

## Compare paired Debug consoles (#269, #279)

Record each installed build, source revision, OS and connection state. Capture both app consoles over the same interval. Start with Today visible and log one synthetic drink on one device. Check the other device for a single new entry without reopening Watered. Check the destination widget or complication separately. Reverse direction, then repeat from an offline Watch, checking local visibility before reconnecting and iPhone visibility afterwards.

These are illustrative sequences. Events can overlap, repeat or arrive in a different order.

| Direction | Source console | Destination console |
| --- | --- | --- |
| iPhone → Watch | `iPhone \| Storage \| drink committed locally` → `iPhone \| CloudKit \| export finished successfully` | `Watch \| CloudKit \| import finished successfully` → `Watch \| Today \| import \| loaded` |
| Watch → iPhone | `Watch \| Add Drink \| saved locally` → `Watch \| CloudKit \| export finished successfully` | `iPhone \| CloudKit \| import finished successfully` → `iPhone \| Today \| import ended \| history loaded` |

A local save can precede connectivity. An export or import describes a store operation and cannot identify the drink. A remote change alone gives no direction. A missing line means that step was unobserved. Check the capture window, process and other refresh triggers such as activation or a query change before diagnosing a stall.

On Watch, `waiting for settings` can occur during initial sync. A failed read can retain previous history or leave history unavailable. Neither proves an empty day. Look for a later successful load and check visible history. Record controlled failures separately when they cannot be reproduced safely on device.

Cache writes and timeline reload requests do not confirm rendering. Capture extension logs separately when available and record what appeared on screen. Share only fixed Watered messages. Omit personal values, identifiers, payloads, paths, URLs and raw system errors.

## Running and inspecting tests

Historical synthetic sync results are in the [Development evidence record](review/176/development-cloudkit-evidence.md).

### Watch HealthKit check (#288)

The shared **WateredWatch** scheme defaults to Release. Temporarily select
**Edit Scheme → Run → Info → Build Configuration → Debug**. Restore Release after the check
and keep the scheme change out of the commit. Wait for Today to load, scroll to Drinks
and tap **Health test** directly below **Today’s Drinks**. The tool is absent from
Release. The probe is independent of the Watch sync switch and Quick Log queue.

**Simulator first.** Look for **Simulator Health store**. Request write access,
refresh permissions, then save one Water sample and verify it locally. Relaunch
and verify the same record again. Delete it and check for no visible match.
Simulator drink history is separate from these HealthKit samples. Record
the runtime and any restricted operations separately from signed results.

**Signed pair.** Use a physical Watch with a HealthKit-enabled provisioning
profile for the cross-device and offline checks below.

**These are real Apple Health writes.** Use a test account or device suitable
for synthetic data. The tool bypasses Watered's normal sync preference only for
the sample you explicitly confirm. It never writes drink history. Leave the app
installed until cleanup is verified. Local records survive relaunch.
On physical Watch, **Show previous samples** reveals records from before the
fresh test session. Starting this session leaves Apple Health data intact.

1. Record the revision, both builds, OS versions and connection state. Tap
   **Request write access** on Watch. Grant Water only. Refresh permissions and
   record the states on both devices. A completed prompt alone proves no grant.
2. Save Water (213 ml). Under **Test samples**, tap **Verify sample** on the
   existing record before writing another. Record all four results for that type.
   **Sync ID** uses the stored identifier alone. **Source + time** checks the app
   source within one second either side of the logged time. **Combined** uses the
   default source and identifier together. **Actual source + ID**
   repeats that query with the source returned by the verified Sync ID match.
   It skips the query unless exactly one sample verifies. These queries request no new
   permissions. “1 verified” confirms identity, amount and time. “1 differs”
   means a result failed those checks. “0 visible” cannot prove absence and
   “2+ visible” is ambiguous. A local match cannot establish iPhone delivery.
   When **Sync ID** verifies one sample, scroll below the results to compare its
   HealthKit source with the default source used by the filter. Record source
   equality and bundle ID equality separately. Matching names alone cannot
   establish that the source filter will match.
   If missing or uncertain, keep the record and investigate before continuing.
   Once confirmed on both devices, save another at a distinct time. In iPhone Health, check the
   source, amount and original time for each. Delete one by its time and short ID
   on Watch. Record the local match count and verify the other sample remains.
   Debug deletion repeats the lookup and requires one verified sample from
   the Watch app or its configured companion. It uses that actual source,
   type and sync ID. Repeat deletion of the first to confirm a missing match
   stops the operation without issuing a second delete.
3. Allow Caffeine and Alcohol. Check 37 mg and approximately 0.93 drinks
   (330 ml at 5% ABV). Revoke one grant, refresh, regrant and refresh again.
   Record where changes propagate. No previous test should be replayed.
4. Disconnect Watch from iPhone and the network. Save a sample, relaunch the
   app and delete a different previously synced sample while offline. Reconnect.
   Verify one new sample at the original time and removal of only the selected
   sample. Check Health directly, independently of Watered's iPhone status.
5. Remove remaining test samples, then confirm removal on iPhone. Record the
   earliest Watch sample date, local counts, observed delays and any untested
   cases in #288. Keep personal Health data out of screenshots and issue text.

Apple [limits the dates available on Watch](https://developer.apple.com/documentation/healthkit/hkhealthstore/earliestpermittedsampledate%28%29).
A zero count cannot prove deletion on the phone. If cleanup is uncertain,
retain the test identity, check the exact sample in Health and remove it manually
if necessary. Record older samples as unverified unless actually exercised.
For #293, test the [agreed fallback](ARCHITECTURE.md#agreed-cleanup-fallback-for-264)
with a controllable earliest date and fake Health store. Check dates before, at
and after the boundary. An older sample skips automatic attempts. Within the
window, exhaust bounded retries for missing results and zero deletions across
restart. Ambiguous matches must never trigger deletion. Verify permission
recovery, transient retries and explicit retry independently
of confirmed removal. No genuinely aged-out sample was available in #288.

### Health import and deletion-cleanup boundary (#176, #215, #177)

`SeparatedHealthWorkerTests` uses cloud-disabled synthetic stores and a fake Health
client to check imported-row non-eligibility, consent changes without backfill,
history removal during upload, and durable cleanup after reopen/authorization failure.
Run alongside `SeparatedDrinkSaveTests` and `SeparatedDrinkDeletionTests` in hosted
unit CI. No personal Health data or device fixture reset is required.

The partial-import characterization test demonstrates the risk of using the default policy:
recovery assumes authoritative local history and interprets missing rows as deletion.
Its passing result does **not** authorize attaching the default Health processing to an incomplete
cloud replica. Explicit `.incompleteReplica` tests now cover missing-row deferral, delayed
arrival after restart, durable deletion markers during upload and cleanup retries.
The app uses the replica policy when cloud history is selected or exists on disk. Verify deletion delivery and account isolation on devices before sign-off. See [the evidence and limitations](review/176/development-cloudkit-evidence.md).
These tests model delivered history changes directly, not CloudKit delivery itself.


For contributor-led local testing, open the shared `Watered` scheme in Xcode and use Product > Test or the test navigator for a focused selection. The selected runtime and toolchain should be recorded with the result.

Agent-run simulator suites default to hosted GitHub Actions. [Continuous Integration](Continuous-Integration.md) owns the pinned environment, execution limits, manual-run instructions and artifact retrieval. `Scripts/CI/run-ios-tests.sh` explicitly refuses local/self-hosted execution; do not bypass that guard.

The helper's stub-based checks are safe locally and do not run the app or a simulator:

```sh
bash Scripts/CI/test-run-ios-tests.sh
```

GitHub Actions runs only `WateredTests` after building the Watch app and extension.
Run the [nine UI journeys](../Scripts/CI/ui-smoke.txt) locally in Xcode using the
Watered scheme and test navigator. Verify all nine pass and report the UI results
separately. Revisit Xcode Cloud after 1.0. The [shared plan](../Watered/Watered.xctestplan)
still excludes `WateredUITestsLaunchTests`. Only actions available in Release belong
in smoke coverage. Debug fixtures provide isolated storage, simulated failures
and Health responses. #138 and #155 remain separate investigations.

The [#112 verification record](https://github.com/franksedivy/watered-ios/issues/112)
supersedes its earlier pending notes: the full local UI selection recorded 47 passes
and five failures on iPhone Air / iOS 27.0. All five repaired scenarios subsequently
passed across focused reruns on Xcode 27.2, with runner-kill interruptions recorded.
PR #178 merged as `f46a2115e5ac9a3de6ede29e3f170e51e1076385`, and #112 closed on
24 November. This is not one clean full-suite pass; local execution exceptions were
task-specific and do not change the agent runner guard. Historical implementation
checkpoints below retain their original evidence and are not current ticket status.

UI tests use `-uiTestingInMemory` with synthetic data. Debug failure hooks include `-uiTestingFailFirstDrinkSave` and `-uiTestingFailFirstDisplayUnitSave`, which require isolated storage. Release builds ignore test arguments. Do not use personal drink history or Health data for automated tests.

## Daily reminders on iPhone (#260)

In a signed Debug build, open **Profile → Developer Tools → Verify reminders**. Record the installed version and build, revision, iPhone model, iOS, time zone, notification settings and Focus. The inspector reads permission without prompting. Use the Profile switch for permission changes.

- Refresh after enabling, relaunching and returning from Settings. Expect three distinct daily IDs with next local triggers at 08:00, 13:00 and 20:00 when active, and zero after disabling. Compare with the [calendar and request tests](../Watered/Tests/WateredTests/HydrationReminderSchedulerTests.swift).
- With permission granted, choose Morning, Afternoon or Evening and immediately lock the phone or background Watered. Each requests the corresponding daily message once after ten seconds. Repeating the same test replaces that test. Tests use separate IDs and can still fire after switching the daily routine off.
- Record observed delivery and tap behaviour separately from pending requests. Check that opening a notification adds no drink and that logging still works after denial or revocation. Test notifications cannot establish delivery at the three daily times with the app closed.

## Watch quick logging (#213, #211)

Check single Crown steps and direction changes on hardware. Compare the selected amount with saved history in ml, US fl oz and Imperial fl oz. Record the underlying ml separately from rounded labels.

Run the WateredWatch scheme on a watchOS simulator and verify Today starts with no drinks in both Debug and Release.
Check that Today reflects saved drinks and the Crown changes the amount only in
Add. Try Add from both pages, cancel once, then save. Relaunching the simulator
app clears the in-memory drinks. Use a paired device for persistence and cloud delivery.

`WatchQuickLogTests` runs in the hosted iOS unit target using the actual Watch draft,
shared catalogue resolver and storage boundary. It checks all display units, Today
updates, captured facts after disk reopening, rollback/retry with the same identity,
changed amounts after failure, catalogue failure and repeated-submit protection.
Existing shared calculation tests remain authoritative; these tests do not model
CloudKit delivery or execute the watchOS UI.

For release verification, use one signed physical Watch/iPhone pair: after preferences have synced,
disconnect the Watch, add one still-water amount, verify Today and Today's Drinks,
and relaunch while offline. Reconnect and verify the same UUID/facts appear once on
iPhone. Record the revision, both builds and hosted result.

In a fresh draft, select Espresso (30 ml), then Latte (250 ml). Change the amount
with the Crown and confirm switching drinks retains it. Cancel without saving.
Open a new draft, save Espresso and check the success haptic. Review large text, Reduce Motion and
VoiceOver. Injected failures cover draft retry. Physical storage failure remains
a separate check.

For sync and Health, use synthetic entries and record the cloud environment.
Confirm Watch imports create no iPhone export jobs. With an eligible iPhone
entry, check that a partial restore alone never schedules cleanup. Delete it,
verify the marker hides late copies on both devices and check that only the
device with prior Health work retries cleanup. Reopen after interruption.

## Watch circular complication (#217)

`WatchComplicationTests` covers agreement with Today (including rounding, negative,
unknown and above-goal values), empty-day rollover and failed-publication retry.
The existing widget codec/storage/timeline suites cover the reused cache boundary.
These tests do not establish watchOS scheduling or face navigation.

On a compatible physical Watch, install a signed build with the Watch app and
`WateredWatchWidget` extension provisioned for the existing App Group. Add Watered
to a circular face slot. Compare with Today at zero, partial and above-goal progress;
log offline, return to the face and record refresh timing. Check a synced change,
midnight, tinted/Always On rendering, smaller Watch sizing and VoiceOver. Tap from
a cold launch and while the app is on Today's Drinks or has Add Drink open: each
must return to the overview without saving. Record revision, Watch build/version,
watchOS version, face/slot and screenshots. Record any delay separately from the local save result.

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
failure before I/O or before acknowledgement. A zero deletion count remains unconfirmed. The seam verifies quantity type,
actual source, sync identity, version, frozen facts and sample UUID. `SeparatedHealthWorkerTests` checks the three-attempt
limit across disk reopens, individual review and the Watch date boundary.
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
   drink. Confirm the drink stays hidden and the sample is never recreated.
   Check the footer shows an unsuccessful local sync after zero removals.
   After three zero results, open **Profile → Apple Health → Syncing issues**.
   Verify the original drink name and volume appear inline. Both badges should
   count the drink once, even with multiple affected types. Tap **Dismiss**.
   Confirm the notice slides out, or fades with Reduce Motion. On relaunch it
   stays hidden without a HealthKit removal acknowledgement. For a temporary
   upload failure, verify **Try again** retries the selected drink and a second
   failure offers **Dismiss** without cancelling automatic retries.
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
`HealthSyncUITests` uses isolated storage and fake permissions for mixed grants
and blocked cleanup while sync is off. The remaining manual coverage is recorded
in [#255](https://github.com/franksedivy/watered-ios/issues/255).
`-uiTestingHealth=…` requires isolated Debug storage. Release ignores it.

Final-screen review still required on a controlled device:

- Profile → Sync with Apple Health: off by default, showing the switch and bottom Privacy & information
  row. Privacy & information contains the explanation/privacy text. Enabling reveals
  permissions and the Debug-only Export status link; disabling hides those controls. Opening and toggling must not request authorization. Review permissions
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
checks passed. At that revision hosted CI selected only `WateredTests`. This local UI pass is not a full app suite,
physical-device authorization test, VoiceOver assessment or Release signing check.

### Device-owned Health regression checks (#264)

- Use the existing deletion notice scenario for owned, unrelated and unavailable
  work. Only a failed lookup emits `apple_health_deletion_notice_fallback`.
  Verify the confirmation remains cancellable and a failed history write still reports an error.
- Exercise the same rolled-back identity through import and explicit resubmission.
  Only the new local commit can capture eligibility. A delayed installation lookup
  must leave a dismissible notice with no retry or sample for the original owner.
- Check removal before, at and after the visibility boundary. Verify that dismissing
  a temporary failure leaves retries active and exhaustion restores the unread badge.
- Use the existing Health UI journeys for badge changes and permission review.
  Confirm propagation separately on a signed pair, since a local acknowledgement
  cannot establish when Apple Health on the other device displays the sample.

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

The main screen shows the sync toggle, Syncing issues only for affected drinks and a final Privacy & information navigation
row. Enabling reveals write permissions and a Debug-only Export status link; that subpage owns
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

Historical evidence only. The sample picker, launch argument and simulated
Crown progress were retired in #240. See [Watch quick logging](#watch-quick-logging-213-211)
for the current flow.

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

### Owner-only Health cleanup (#293)

`HealthExportTests` uses synthetic HealthKit quantities and injected source
attribution. Reject unrelated sources, multiple matches, changed quantities,
dates, types and identifiers. Zero matches or zero deletions never prove success.
`SeparatedHealthWorkerTests` covers copied and unbound queues, interrupted final
attempts, explicit retry, dismissal and the dates either side of the Watch
boundary. A controlled client holds deletion open while two saves, history
reads and a second deletion commit with uploads enabled and disabled.

For #294, use one signed pair and synthetic drinks. Record both builds,
permissions, Health source, time and amount. Enable sync on each test device
after installing the first owner-aware build. Old development queues are inert.

1. Log two similar Watch drinks and confirm both in Health. Disconnect the Watch,
   delete one on iPhone and reconnect. Verify only the targeted sample disappears.
   Repeat with Watch sync off and again with a revoked grant restored later.
2. Check missing samples, Try again and Dismiss. Inspect Health independently.
   Keep an untested real aged-out sample distinct from simulated boundary coverage.
3. Check relaunch with the original identity, restored history on an additional
   phone and re-pairing where available. Confirm no takeover. Record missing
   scenarios and check the manual guidance without resetting a personal store.
4. Verify repeated saving and navigation during a controlled stall under #300.
   The worker test alone cannot establish signed UI responsiveness.

### Watch Quick Log and Apple Health (#292)

Use **Today’s Drinks → Apple Health** for normal Watch logging. The simulator
uses an isolated fake client. **Health test** is a separate Debug probe.
`SeparatedHealthWorkerTests` exercises Quick Log with water, latte and beer,
per-device consent, delayed grants and a failed store open.

For the signed review in #294, record the revision, both build numbers, OS
versions, iCloud environment and per-type grants. Use synthetic drinks.

1. With iPhone sync on and Watch sync off, log on Watch. Verify no Health
   sample appears after import. Turn Watch sync on without a permission prompt.
   Use Review permissions for undecided grants. Existing grants may already
   appear on Watch. Refresh after changing a permission on iPhone.
2. With iPhone sync off and Watch sync on, log water, latte and beer offline.
   Reconnect and verify quantities, original timestamps and one sample per
   eligible type in Health. Revoking caffeine must leave water independent.
   Restore access and check that denied and disabled gaps stay empty.
3. Exercise temporary failures, permission blocks and unresolved removal.
   Check targeted retry and dismissal. Verify the removal independently
   in Health after #293, including the companion-source case.
4. On iPhone, check that the footer below the toggle is absent before the first
   result and shows only the last local sync date and time thereafter. Check the Stats icon
   and detail, badge counts before and after viewing issues, and empty state.
   Check Review permissions, Try again, Dismiss and Reduce Motion. Verify the
   original drink or labelled fallback quantity, owner-loss instructions and
   Release absence of Export status.

### Watch Health storage and lifecycle (#291)

`SeparatedHealthWorkerTests` exercises the Watch session with an injected
opening failure, a recording client and separate synthetic disk stores.
Check immediate suspension, pending work after relaunch, a completed import,
the moving cleanup window and retention of unresolved removal after reopening.
The normal simulator session must use a fake client and start with sync off.
The separate Debug Health test is an explicit exception for synthetic samples.

On a signed Watch, verify existing settings, Today and offline logging survive
an upgrade and relaunch. Check that activation does not prompt for permission.
Confirm the Release provisioning profile supports HealthKit. With an injected
Health store opening failure, check that Today remains usable and Try again
opens the original store. Never delete a development store to provoke failure.
With Watch sync enabled, verify a pending eligible sample resumes once
after suspension and that an imported drink produces no new work.

### Replica save and deletion recovery (#290)

Use `SeparatedDrinkSaveTests` and `SeparatedHealthWorkerTests` with independent
history and Health stores and a fake Health client.

- In Debug, `Health | Local queue work committed` confirms only the device-local
  queue save. Each successful HealthKit write logs its measurement type, for
  example `Health | Water sample saved` or `Health | Caffeine sample saved`.
  No amount, drink name or identifier is logged. `Health worker | upload acknowledged` confirms the local acknowledgement.
  Identical worker outcomes can share one line per pass.
- Hold a permission refresh on iPhone and Watch with sync on and off. Log two
  drinks, open history and delete one before releasing the refresh. Expect no
  permission checks from logging and no exports for types granted only later.
- Hold the worker access check, upload and removal separately. Save two drinks
  and delete the original before releasing each response. A deletion before
  submission cancels the write. A late successful write requires verified cleanup.
- Hold a scheduled retry during its access check and save another drink. Release
  the check and verify that the original retry and the new upload each finish once.
- Roll back history, then retry the same draft ID. Expect one entry and only the
  types eligible when saved. Import the failed ID without retrying in a separate
  run and expect no write.
- Fail the local Health queue commit. Expect a saved drink, a separate Health
  warning and no backfill on restart. Reopen with a durable job and verify one
  export per eligible type with the original timestamp and quantity.
- Reopen with an interrupted job and missing replica history. Expect no Health
  activity until a matching row arrives. A deletion marker wins over a visible copy.
- Fail the marker save, then fail cleanup preparation on retry. Only the second
  attempt hides the drink. Save another drink before recovery and verify that
  cleanup targets only the original sample.

After Watch wiring, repeat on a signed pair with the Watch offline. Verify one
sample after reconnect, then delete while offline and verify removal after sync.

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

At this checkpoint hosted iOS execution was pending. The Debug launch check
covered store opening only. Today had no real save control at that point.
Physical Watch save/restart, watchOS runtime metadata evidence, actual process-kill
failure recovery and CloudKit generated managed-object-model acceptance remain
unverified. Neither entitlements nor production/development cloud sync were enabled.

Frank reported the Watch check looked good on 6 December 2026 after the requested
launch/relaunch smoke check with Today unchanged. This is user-reported acceptance
of local opening and the existing screen, not physical save/restart coverage. Exact
installed revision/build, watchOS version and individual log output were not captured.

### Isolated Watch storage diagnostic — 6 December 2026 (#175, #210)

Historical evidence only. #240 retired this diagnostic and its two dedicated tests.
`WatchLocalStoreTests` and `WatchQuickLogTests` still cover persistence and retry.

At this checkpoint Debug builds exposed **Menu → Storage check**. The diagnostic opens only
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

### Migrate a pre-release install to Development iCloud (#226)

With the intended iCloud account signed in, run the Development-signed Debug
app with `-enableDevelopmentCloudHistory`. Watered copies the current local
history once into its sync store and retains the original database and
device-local Health store. Later ordinary
Debug launches reuse the published store. The existing Development container
can also import earlier synthetic drinks.

Open the cloud button on Today and confirm **iCloud Development** appears at the top of Profile. Check one of your
existing drinks in Stats and in the Development private database. The card
means the local copy opened for sync. CloudKit Console confirms upload.

## Watch drink availability (#234)

`WatchDrinkAvailabilityTests` covers initial/legacy defaults, copied preferences,
disk reopening through the Watch reader, captured-fact preservation and save rollback.
Run it with the settings resolver, persistence and store-upgrade suites in hosted CI.

On a signed iPhone/Watch pair, open Profile → Syncing → Apple Watch, browse categories
and change selected drinks. Verify the four defaults on a fresh synthetic store,
still water remaining selected, selection after relaunch and unchanged drink history.
After iCloud delivery, inspect `WatchTodayHistory.settings.watchDrinkIDs`, disconnect
and relaunch Watch to verify the persisted selection. Verify the new settings attribute
in the appropriate CloudKit schema before claiming Production delivery. Verify the
Watch Drink picker contains the enabled active drinks, uses the selected
drink’s captured facts and retains drink/amount after an injected failed save. Check
a single still-water selection omits the Drink picker. After reconnecting, confirm
each new entry appears once on iPhone with the selected drink and amount. Review
category navigation, checkmarks, Dynamic Type
and VoiceOver on iPhone; no device acceptance is implied by unit tests or compilation.

For pairing visibility, verify no paired Watch hides the Apple Watch row, pairing
shows it, and disconnecting a paired Watch leaves it editable. Reopen Profile and
foreground the iPhone app after pairing/unpairing; also review switching the active
Watch. `WatchPairingObserverTests` checks pending activation and confirmed pairing
transitions; these tests do not simulate system WatchConnectivity delivery.

Recorded physical results and the pending cooled-device check are in the
[device sync verification record](review/234/device-sync-verification.md).
