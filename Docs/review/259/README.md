# Profile reminders (#259)

Debug · iPhone 17 Pro simulator · iOS 27.3 (24C64) · Xcode 27.3 (27C47) · macOS 27.2.1

Build 526 compiled the #259 changes on top of `aea9d26` in a temporary copy. Capture build 527 opened Profile automatically with in-memory stores and invoked the switch handler after five seconds. A temporary client delayed authorisation for five seconds and accepted all requests.

| Off | Checking | Enabled | Denied on return |
| --- | --- | --- | --- |
| ![Switch off](off.png) | ![Switch on while checking](checking.png) | ![Switch on](enabled.png) | ![Switch off with explanation and Settings link](denied.png) |

The times and Syncing section stayed in place through enablement. Opening Settings backgrounded Watered and the fixture changed permission to denied. Returning to the same process switched the control off and showed recovery guidance. Saved opt-in remained intact.

Manual taps, the system permission sheet, real revocation and delivery remain for #260.
