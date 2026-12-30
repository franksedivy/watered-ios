# A smaller test suite for Watered

[Review outcome](https://github.com/franksedivy/watered-ios/issues/228) at `b6fb4fc` — 560 included declarations fell to 466 (down 16.8%), including 54 UI methods reduced to nine. Frank accepted the shortfall against 50% to retain regression coverage. At `990105c`, 432 iPhone unit declarations, 33 Watch unit declarations and nine UI journeys total 474. Executed tests are counted separately. See [UI timings](Continuous-Integration.md#ui-coverage-through-10).

## Original proposal

Proposal for [#228](https://github.com/franksedivy/watered-ios/issues/228) · 12 December 2026

Aim to halve the suite while keeping the numbers people see correct and their history safe. Give each behaviour one primary place to test it. Repeat a check at another level only when it can catch a different failure.

For example, a unit test proves that a 250 ml latte at 90.6% contributes 226.5 ml. A disk test proves that the saved contribution survives a catalogue change. A UI test proves that deleting the drink updates Today and Stats. Only the first needs to exercise the full calculation range.

## Proposed structure

Keep the existing targets. Group tests by the behaviour they protect within each target. These are planning estimates, subject to reviewing individual tests.

| Level | Where it belongs | Proposed count | What it should prove |
| --- | --- | ---: | --- |
| Unit | Swift Testing in WateredTests, including shared Watch logic from WateredWatchTests | 160 | Calculations, catalogue rules, date filtering, display formatting, selection and state changes work with fixed inputs. |
| Integration | Swift Testing in the same target, using synthetic stores and controlled clients | 80 | Saving, reopening, repeating, deleting, migration, Health retries and widget publication work across components. |
| UI smoke | XCTest in WateredUITests | 12 | People can complete essential journeys through the actual controls. |
| Manual review | Existing [testing guide](TESTING.md) | — | Assess visual quality, motion, spoken feedback, physical Watch interactions and real service delivery. |

The proposed **252 automated tests** leave room for five more within the target. Protect unique failure cases even if the split between levels changes.

## What stays

- **Numbers.** Use independent expected values. Check 250 ml at 32 mg per 100 ml gives 80 mg of caffeine, two 60 mg shots give 120 mg regardless of cup size, and 200 ml at 13% ABV contains 26 ml of pure alcohol even when goal credit is zero. Keep water content separate from goal credit. Preserve unknown, known zero and historical negative contributions.
- **Units and totals.** Check one US fluid ounce against 29.5735 ml and one imperial fluid ounce against 28.4131 ml within 0.0001 ml. Keep full precision until display. Check 90.699% displays as 90.6% for contribution and 91% for progress. Use fixed dates and time zones to test midnight and daylight saving. Two 250 ml waters against a 2,000 ml goal give 25% today and 0% after rollover with no new entries.
- **History and settings.** Save before updating visible state or reporting success. Inject failure and retry once. Reopen a temporary disk store, preserve captured facts, repeat under current rules with a fresh identity and delete one of two identical drinks. Check a changed goal commits once on dismissal and a display-unit change adds no goal history.
- **Infrequent failures.** Keep interrupted migration, duplicate settings, permission changes, per-type Health retries, deletion during upload and incomplete cloud imports. Verify no automatic backfill or silent reset. Control clocks and callbacks. Keep Watch offline saves and widget publication failures separate from real device delivery.

## What to consolidate or retire

| Review first | Keep | Retire once covered |
| --- | --- | --- |
| WateredUITests | Reuse the two-identical-drinks deletion journey. Check Today goes from 500 to 250 ml and Stats retains one entry. | Separate launch, button existence and sheet-opening checks that this journey already exercises. |
| AddDrinkCategoryUITests and StatsDrinkEntryDetailUITests | Representative preparation, draft restoration and saved-detail journeys. Exercise unit pairs and drink variants in Swift Testing. | Repeating the same navigation for each category, serving size or conversion direction. |
| DrinkCatalogueTests, DrinkCatalogueManifestTests and Reviewed…EstimateTests | Load the real bundle once per relevant scenario. Keep malformed input boundaries and reviewed values for distinct calculation rules. | Repeated valid decoding examples, incidental ordering assertions and hard-coded version strings unrelated to compatibility. |
| WateredTests, DrinkEntryTests and HydrationTrackerTests | Focused conversion, grouping, progress and calendar tests. Keep explicit checks for unknown totals. | Property echoes, description formatting with no consumer and repeated single-drink totals already covered by mixed entries. |
| HealthExportTests and SeparatedHealthWorkerTests | Map each failure to the active worker or a supported upgrade path. Preserve consent, frozen payloads, recovery and cleanup. | Combined-store duplicates only after confirming the old path has no remaining caller or migration responsibility. |
| Debug and Watch diagnostics | Keep rollback and reopen coverage against the real storage boundary. | Tests solely for rehearsal controls when those controls are removed. Removing the already skipped launch fixture earns no reduction. |

For the 12 UI places, start with logging and deletion, recent repeat, failed save and retry, draft restoration, unit change with a draft, alcohol preparation, saved detail, goal dismissal, failed settings save, mixed Health permissions, blocked cleanup and cancelling deletion. Keep each journey independently runnable.

## How to judge the reduction

At `cdbd2df`, the [shared plan](../Watered/Watered.xctestplan) covers 440 declarations in WateredTests, 22 in WateredWatchTests hosted by the same iOS target, and 53 included UI methods. **515 → 257 or fewer** meets the 50% goal. The proposed 252 would remove 263 declarations (51.1%). No removals have been made.

Count each Swift Testing declaration once, including parameterized tests, and each uncommented XCTest method once. From the repository root, repeat these counts with the final commit substituted for the baseline hash.

```sh
git grep -E '^[[:space:]]*@Test([ (]|$)' cdbd2df -- 'Watered/WateredTests/*.swift' 'Watered/WateredWatchTests/*.swift' | wc -l
git grep -E '^[[:space:]]*func test[[:alnum:]_]*[[:space:]]*\(' cdbd2df -- 'Watered/WateredUITests/*.swift' ':(exclude)Watered/WateredUITests/WateredUITestsLaunchTests.swift' | wc -l
```

For each group removed, record the failure it caught and the surviving test or reason for retirement. Report executed cases and runtime separately where available. Moving cases into a loop or skipping tests gives no evidence of less work.

Run the retained suite in [hosted CI](Continuous-Integration.md). It selects WateredTests only. Run changed UI smoke journeys separately with synthetic data and record revision, environment, failures and skips. Watch logic hosted on iOS still needs the existing device checks for watchOS behaviour.

## Why this shape

Use UKRAINE to review unit coverage, key functionality, repetitive tasks, common actions, infrequent paths, non-deterministic conditions and usability. Frequency alone would undervalue recovery. [QualityWorks](https://medium.com/qualityworks-blog/test-automation-best-practices-deciding-what-and-when-to-automate-ad139df2488a) helps prioritise repeated manual effort and stable smoke checks. [Apple’s testing pyramid](https://developer.apple.com/documentation/xcode/testing) guides where each check belongs.
