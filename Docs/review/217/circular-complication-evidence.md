# Circular Watch complication — #217

12 December 2026. Branch `feature/217-watch-complication`, based on `cdbd2df`.
Related release context: #210 (retired tracker); milestone 0.7.

## Final behaviour

A circular WidgetKit complication shows an exact hydration progress ring and a
centred vector drop. Drop fill rounds to the nearest quarter at 12.5%, 37.5% and
62.5%, but stays at 75% until actual progress reaches 100%. Partial fills have a
subtle static S-curve. There is no visible percentage; VoiceOver retains it.
Unknown/unavailable uses the outline with an explicit VoiceOver description.

The Watch publishes the same committed `WatchTodayHistory.snapshot` displayed by
Today, using the existing atomic protected summary cache. Publication follows
activation, successful local saves, cloud imports and local-day notifications.
Failed cache writes retry at the next refresh without affecting drink saving.
Midnight timeline entries clear yesterday's progress and retain saved settings.
The cache reflects the last successful Today refresh; WidgetKit controls scheduling.
Tapping selects Today and dismisses any open logging sheet without saving.

Both widget extensions share `Resources/WidgetAssets.xcassets`. The Watch Info.plist
now sits inside `Watered/Watered`. Other placements, Smart Stack layouts, new sync
infrastructure and automatic logging are outside this change.

## Visual evidence

![Final curved quarter-fill states](curved-drop-states.png)

SwiftUI ImageRenderer, 44-point circular content at 3× scale on macOS, using the
actual final vector view. This is synthetic off-device evidence, not a face capture.
Frank confirmed signing works, the complication displays, and the final design
looks good on his physical Watch. He previously tried Simi Modular and Meridian.
The exact device model, watchOS version and installed binary identity were not
captured; visual approval alone does not establish refresh or tap acceptance.

## Verification

- Final Debug Watch app and embedded extension build: Xcode 27.2 (27B52), watchOS
  Simulator, signing disabled; `/tmp/watered-217-curved-drop.log` passed.
- Earlier Release Watch build passed before the final artwork/plist refinements;
  it is not a final Release verification.
- iPhone app and test targets compiled with `build-for-testing` before the final
  quarter-fill cases and resource/plist moves. The iPhone widget extension then
  built successfully from the shared Resources asset path. No local simulator
  test suite ran; hosted unit CI is reported on the PR.
- Standalone macOS Swift checks using the real presentation/timeline/route sources
  passed progress agreement, midnight rollover and route validation. Additional
  checks passed immediately below/at quarter transitions, 87.5% and 99.95% (still
  three quarters), goal/overflow, negative, unknown and unavailable.
- `WatchComplicationTests` adds regression coverage for Today agreement, quarter
  thresholds, midnight and failed publication/retry. Existing widget codec,
  storage and timeline tests cover the reused cache boundary.
- WidgetKit simulator logging originally identified `imageTooLarge` for the shared
  168 × 168 bitmap. A Watch-specific 32 × 32 rendition resolved that archive error;
  a subsequent circular timeline request succeeded on Series 12 (42 mm), watchOS
  27.2. The final Watch drop uses vector drawing instead of the bitmap.
- Removed the mismatched default Data Protection entitlement from the Watch
  extension; Frank confirmed signing success. Explicit cache file protection and
  SwiftUI privacy-sensitive marking remain.
- Plist lint, full diff review and whitespace checks passed.

The verified local Watch app/extension version is 0.7 (1), retaining the existing
Watch numbering contract. `BuildNumber.txt` records the final local counter, 446, in this PR. This global
counter is separate from the existing Watch app/extension version 0.7 (1).

## Remaining checks

Use the [physical Watch checklist](../../TESTING.md#watch-circular-complication-217)
for refresh timing, offline/synced updates, midnight, Always On/tint/privacy,
VoiceOver and tap navigation from cold launch, history and an open logging sheet.
Do not treat the off-device render or focused checks as full device/CI coverage.
