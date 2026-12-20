# Watch availability and sync investigation — #234 / #238

Device review performed 20 December 2026 on the then-uncommitted `feature/234-watch-drink-availability`
checkout based on `049945c`. The inspected physical iPhone Air had Watered 0.7 (469)
and iOS 27.3 (24C69). Watch target build numbering remains 1, so that number cannot
establish a binary-to-revision match. Hosted CI results belong to the commit run and owning issues; this record describes
physical observations. Local Xcode 27.3 Debug builds succeeded for Watch and iPhone
`build-for-testing` (compilation only), with unsigned generic simulator destinations.

## Schema recovery

The iPhone saved the new selection locally, while CloudKit rejected
`CD_PersistentAppSettings.CD_watchDrinkSelection` as absent from Production.
Frank added the String field in Development, reviewed a one-field deployment diff,
deployed it and restarted both apps. He confirmed selection receipt and restored
history syncing. This was an omitted schema deployment, not a local-save failure.

## Physical offline review

Frank reported Wi-Fi and Bluetooth both disabled on Watch, then confirmed:

- Enabled drinks remained available.
- An Energy drink of 250 ml saved once and updated Today while offline.
- After force-closing/reopening offline, the entry, Today and selection remained.
- After reconnecting, the entry arrived once on iPhone and remained once on Watch.

These are recorded device observations, not automated test results or broad coverage
of every drink/preparation, failed-save injection or every connectivity condition.

## Subsequent export stall (unresolved)

Frank deselected a drink and deleted history entries. Read-only copies of device
stores showed the iPhone had saved these changes but the Watch still had its previous
selection and three fewer deletion markers. The iPhone's last recorded export ended
at 13:49:27 UTC; subsequent local transactions were present through 13:50:16. The
Watch completed imports without receiving those changes. The scheduler emitted
`BGSystemTaskSchedulerErrorDomain Code=3`; that alone does not establish a cause.

After Frank closed the iPhone app and opened it from the Home Screen:

- iPhone export completed successfully at 13:55:26 UTC.
- Watch import completed at 13:55:28 UTC.
- Both stores then agreed on selection and deletion markers.
- Frank confirmed the updated Watch picker and history were visible.

This confirms recovery after relaunch, not a fixed scheduler or a requirement to
restart. Whether the earlier session was debugger-attached remains unconfirmed.

## Investigation

The current save paths explicitly commit to the shared history store. Review found
no edit-triggered container recreation. The cloud container is retained by AppStores;
Health uses its separate local store, and the widgets consume published summaries.

A controlled preference edit in the existing Home Screen-launched session saved at
13:57:00 UTC; an export began at 13:57:29 without restarting. At 13:59 UTC it still
had no end date or recorded error, and one record remained
marked for upload. Receiver inspection failed because the device tunnel disconnected.
This distinguishes the current export-in-progress from the earlier absence of an
export event; neither state alone establishes a permanent stall. Completion and receiver
state were unverified at that checkpoint; the later archive findings below establish
operation completion, but not receiver delivery.

Apple identifies the exact scheduler message as framework-generated and advises
against adding internal background-task identifiers. Export timing is system-managed;
there is no public timing-control API. These facts do not prove the observed stall
was harmless or identify a Watered defect:

- [Apple DTS response](https://developer.apple.com/forums/thread/824836)
- [TN3164: Debugging synchronization](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer)
- [TN3163: Understanding synchronization](https://developer.apple.com/documentation/technotes/tn3163-understanding-the-synchronization-of-nspersistentcloudkitcontainer)

A scoped `log collect` attempt could not run because attached-device log collection
requires root; `sudo -n` also failed because a password is required. Frank subsequently
collected the archive analyzed below. Device store copies remain outside version control; this document contains no drink-history payloads or record IDs.

## Captured system-log findings

Frank collected `/tmp/watered-export-stall.logarchive` with administrator access.
Inspection used `log show --info --debug` and filtered the Watered process and its
CloudKit store's scheduler activity. Archive display times were UTC+1; the times
below are normalized to UTC to match the persisted events above.

- From 13:49:27 through 13:57:41, 20 scheduler evaluations for this store's export
  activity included `Thermal Policy`, `thermalLevel > 10`, and `Decision: AMNP`.
  Several also included `deviceActivity == 1 AND deviceWarm == 1`.
- At the precise local-save times (13:49:40, 13:49:46, 13:49:57 and 13:50:16),
  CloudKit logged updates to its export background-task request. Save detection was
  therefore working during the earlier stall; the scheduler was denying execution.
- The controlled change's modify-records operation started at 13:57:29.890 and
  finished at 13:59:49.628 in the same process (PID 2246), without a process restart.
  The subsequent export scan reported zero objects needing export. Some completion
  details are privacy-redacted; receiver delivery is not established by this alone.
- At 13:58:31 the scheduler allowed an export activity. At 13:59:33 it reported no
  launch acknowledgement within 61 seconds and resubmitted with a 3600-second delay.
  At 13:59:49 it rejected a stale acknowledgement. The cause of that missed
  acknowledgement is not established. App foreground transition and operation
  completion occurred together; this does not prove which caused the other.

The first delay now has direct evidence of thermal/system deferral rather than an
omitted save or another schema rejection. The later acknowledgement timeout is a
separate unresolved scheduling symptom. No application retry/reopen workaround was
added, and no permanent fix is claimed. Next verify one preference edit after the
phone has cooled, without force-quitting, then inspect export and Watch receipt.
Do not infer a temperature in degrees from the internal thermal level.

## Remaining acceptance

- Cooled-device preference-change delivery without force-quitting remains pending.
- Physical water-only picker, unpaired/disconnected iPhone row visibility, Dynamic Type
  and VoiceOver checks are not recorded as passed.
- The missed launch acknowledgement is not diagnosed as an application defect or fixed.
- No release approval, PR or merge is implied by these observations.
