# Physical-device flow evidence — #237

Evidence reported by Frank during the guided checks in this implementation chat,
after the simulator review. These are user-observed results, not agent-operated
hardware tests. The session date was not independently established.

## Environment and identity limits

- iPhone Air: iOS 27.3.
- Apple Watch Series 10: watchOS 27.3.
- Frank confirmed the WateredWatch scheme built, installed and opened Today on
  the physical Watch before testing.
- Exact installed app/extension build numbers and source revision were not
  captured. The current checkout alone does not establish installed binary identity.
- Face name, circular slot, exact tested percentage and screenshots were not
  supplied. No UUID or complete captured-fact inspection was performed.

## Completed checks reported by Frank

- Connected Watch save: 250 ml still water closed the sheet, increased Today by
  250 ml and created exactly one corresponding entry in Today's Drinks.
- With both Watch Wi-Fi and Bluetooth off, a 150 ml still-water save closed the
  sheet, increased Today by 150 ml and created exactly one entry.
- After restarting the Watch while still offline, the total was unchanged and
  the 150 ml entry remained exactly once.
- After reconnecting, that entry appeared on iPhone exactly once with its original
  logging time after about one minute; no duplicates observed.
- Circular complication ring matched Today at the current percentage, and the
  quarter-step drop looked appropriate. Specific zero/above-goal cases were not tested.
- Tapping the complication from history opened Today's overview without changing
  the total.
- Tapping with an unsaved Add Drink draft dismissed it, opened Today and created
  no entry; total unchanged.
- After restarting the Watch, tapping the complication first opened Today with
  unchanged total and no new entry.
- A 100 ml Watch save refreshed the complication to match Today within seconds.
- A 150 ml iPhone save refreshed the Watch complication after about one minute
  without opening the Watch app. Watch Today increased by 150 ml with one new entry.
- Always On: ring and drop stayed legible while dimmed and returned to normal on
  wrist raise with the same progress.
- VoiceOver announced hydration progress matching Today; double-tap opened Today,
  where progress and goal were read correctly. VoiceOver was restored to off.
- Crown amount selection was smooth in both directions and readable. Dismissing
  without saving left Today unchanged.
- A further 100 ml Watch save produced a confirmation haptic, dismissed the sheet,
  increased Today by 100 ml and created one new entry.
- Tinted face colour kept ring/drop clear with unchanged progress. Original colour
  restored.

## Remaining evidence

- Midnight rollover: explicitly deferred by Frank. Observe the face before opening
  Watered after real midnight, then verify the new day's total/history and retention
  of yesterday's iPhone history. Do not change the device clock for this check.
- Complication at zero and above goal; offline complication refresh timing was not
  observed (offline saving/persistence passed separately).
- Privacy-sensitive rendering when locked; Always On readability does not establish
  privacy behaviour. Large text and smaller-Watch layout are not covered by this run.
- Capture installed build/revision identity and face/slot details for acceptance;
  UUID/captured-fact comparison remains separate from the visible sync checks above.
- Remaining iPhone flows listed in the [simulator record](simulator-flow-checks.md):
  repeat, coffee preparation, imperial units, goal edits, Stats, widget placement,
  large text and injected save failure/retry. These are untested scenarios, not
  observed failures or a claim that every scenario blocks #237 independently.

The physical observations cover the previously blocked Watch interaction scenarios,
but do not turn the simulator attempt into a pass. Hosted build/unit evidence is
in [CI guidance](../../Continuous-Integration.md#integrated-watch-complication-verification--18-december-2026).
## Scope decision for PR review

Frank accepted the recorded checks for this toolchain update and requested a PR.
Remaining regression coverage above is deferred to the UI phase, including midnight
rollover. These gaps remain untested, not passed. Installed binary identity limits
remain recorded; this is not production release approval.
