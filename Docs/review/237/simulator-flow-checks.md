# Xcode 27.3 simulator flow checks — #237

18 December 2026. Checkout: `e27c61793db2e63a78d467235d56773ae3fcbaa6`,
`feature/237-xcode-27-3`. Xcode 27.3 (`27C47`). Manual computer-use checks;
no local automated simulator suite was run.

## Observed passes

On iPhone Air / iOS 27.3, the existing installed app reports version 0.7 (447).
Its exact installed binary-to-commit mapping was not independently established.

- Opened Today in the empty state.
- Opened Add Drink, selected Still water and 250 ml, and saved.
- Returned to Today: 250 ml total, one 250 ml still-water row, 100% hydration
  impact, 9% progress against the existing 2700 ml goal.
- Changed Profile units to US fl oz: Today and the entry displayed 8 US fl oz,
  goal displayed 91 US fl oz; Profile's underlying goal remained 2700 ml.
- Restored millilitres: total and entry returned to 250 ml; goal remained 2700 ml.
- Terminated and relaunched the app. The same single entry, total, goal and
  progress remained visible. The synthetic entry was left in the simulator.

A fresh unsigned Debug `WateredWatch` build from this checkout, including
`WateredWatchWidget`, passed with Xcode 27.3. Derived data:
`/tmp/watered-237-watch`; build log: `/tmp/watered-237-watch.log`.
Installed and launched on Series 12 (42 mm) / watchOS 27.3. Today rendered
46% and a 2100 ml goal. This is launch/render evidence only; the origin of that
pre-existing state was not established and it is not sync evidence.

## Automation limitations and remaining simulator checks

Device Hub initially exposed only outer window controls. Resetting computer-use
restored iPhone accessibility and allowed the checks above. A request to inspect
Xcode failed with an expired continuation. Watch screen interactions then failed
twice with `noWindowsAvailable`, despite the screenshot showing the app.
These are automation blockers, not established application defects.

Watch quick logging, history, relaunch persistence and complication placement/tap
navigation remain unverified. iPhone repeat, coffee preparation, imperial units,
goal edits, Stats, widget placement, large text and injected save failure/retry
were not checked in this session. This is partial smoke evidence, not completion
of #237 or a full UI regression pass. Unrelated local build-counter and reduced
suite document changes were not included in this record.

## Physical-device follow-up

Subsequent [physical-device results](physical-device-checks.md) record Frank’s
completed checks and remaining gaps. The list below is the original checklist,
not a claim that those subsequent checks are still unperformed.

### Original checklist

Use a signed, revision-identified iPhone/Watch pair on 27.3 and record versions:

- Offline Watch logging, relaunch persistence, then reconnect and confirm exactly
  one corresponding iPhone entry with matching captured facts.
- Circular complication agreement with Today at zero, partial and above goal;
  refresh timing after local and synced changes, and midnight rollover.
- Complication taps from cold launch, history and an open Add Drink sheet must
  return to Today without saving the draft.
- Always On/tinted/privacy rendering, small-screen readability, VoiceOver,
  Digital Crown interaction and haptics on hardware.

See [the Watch checklist](../../TESTING.md#watch-circular-complication-217).
No PR or release was created, and no issue was marked complete.
