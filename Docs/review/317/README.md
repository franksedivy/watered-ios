# Watered 0.8 before the 0.9 redesign

[Review #317](https://github.com/franksedivy/watered-ios/issues/317) · [Navigation and shared presentation #309](https://github.com/franksedivy/watered-ios/issues/309)

Captured 1 January 2027 on iPhone Air simulator, iOS 27.3, English (UK), light appearance. Source 1c4ee56, Debug build 854. A temporary launch fixture selected existing routes and supplied synthetic drink entries in memory with Health simulated off. No layout changes. The fixture was removed and the unmodified app rebuilt. The screenshots establish appearance only. They do not prove navigation, persistence, Health behaviour or device performance.

## Review the four routes

| Today at 28% | Stats | Add drink | Profile |
| --- | --- | --- | --- |
| [![Today](partial.png)](partial.png) | [![Stats](stats.png)](stats.png) | [![Add drink](add.png)](add.png) | [![Profile](profile.png)](profile.png) |

| Empty | First drink | Above goal | Empty Stats |
| --- | --- | --- | --- |
| [![Empty](empty.png)](empty.png) | [![First](first.png)](first.png) | [![111%](full.png)](full.png) | [![Empty list](stats-empty.png)](stats-empty.png) |

## Agreed direction

### Today target for 0.9

[January reference · Hello 2027](today-target.png) · Compare with [first drink](first.png) and [28%](partial.png). The reference includes a 1.0 feature. Its example amounts are illustrative.

- **Hierarchy (#318, #367).** Lead with a light percentage and smaller percent sign, then the daily goal with its value emphasised. Review without the old progress track. Show the real amount in the Water row. Keep 111% readable above a full vessel. Omit the “Updated” pill and its space through 1.0. It belongs to the post-launch exploration of weather and health adjustments (#376).
- **Light (#307, #323).** Give each scene its own water styling. Keep edge reflections on the glass separate from the waterline. Test both system appearances.
- **First drink and messages (#372, #375).** Before logging, point to Add Drink. After a successful save, reflect the actual state. Pair an app-authored occasion banner with appropriate progress copy, independent of lighting.
- **Measurements (#373, #374).** Frank chose estimated hydration from all drinks for Water. Use the same unclamped hydration credit as the percentage, independent of stored water content and raw drink volume. Show estimated caffeine in mg and alcohol in g. Preserve unknown amounts. Review indicator scales before assigning colours. Keep individual entries reachable in Stats during 0.9 and History in 1.0.
- **1.0 only (#371).** Add the seven-day alcohol-free tracker above measurements in 1.0. Omit the row and its space in 0.9.

### Other routes

- **Stats → History · #328 (1.0).** Frank chose History for the redesign. Keep Stats unchanged in 0.9 and check saved-drink access from the existing flow. Frank will explore mockups during 0.9. Review them before implementing the new tab label, title, icon, empty state, list and detail. Neither baseline capture shows a title or Profile action.
- **Add drink · #325, #326, #94.** Keep the picker, category strip and confirmation action. Compare the [earlier design](../../Design/0.3%20Add%20drink%20UI/Add%20drink%20%5B1st%20drink%20-%20water%5D.png) with the compact capture. Revisit the distinction between disabled confirmation and selectable categories and the first visible volume. Inherit Today’s current theme (#377). Replace the static subtitle with Now or an earlier time today (#378). Previous dates are deferred (#69). Keep liquid simulation outside this sheet.
- **Profile · #330, #331.** Keep the sheet and native controls. Review personal details first, then daily goal and units, reminders, connections and Manage Data (#379). Agree optional fields and storage before implementation. Check the no-details state and the Profile icon. Developer Tools are Debug-only. The in-memory capture omits reminders and a paired Watch. A signed-device review is still needed. No separate current Profile or history-detail design was available for comparison.

## Agreed design principles

- Use native Apple typography with Dynamic Type.
- Use SF Symbols for system actions and SF Giant where it makes drink categories easier to recognise (#348).
- Prefer native Liquid Glass controls and materials, with accessible alternatives.
- Use semantic design tokens that adapt to appearance and accessibility settings.
- Keep spacing, alignment and interaction states consistent across surfaces while respecting each platform.

The examples below guide implementation. Final values and component behaviour belong to #367–#369.

| Role | Starting point for review |
| --- | --- |
| Hierarchy | Native large titles, centred progress display, title3 for context and goal, headline for row titles, body for values, subheadline for explanations and caption for metadata. Use Dynamic Type. Scale the existing 96 pt display and 44 pt empty headline, allowing reflow before truncation. |
| Layout | Start with Today’s 16 pt horizontal inset, align the cards with the title and use 24 pt between sections. Keep readings centred and align row labels to leading and values to trailing. Preserve native list and sheet margins. |
| Symbols and actions | SF Symbols for navigation and system actions. Reserve drink artwork for choices. Compare normal, pressed, disabled, busy and retry states with a minimum 44 pt iPhone hit area. Keep cancel and destructive actions distinct. |
| Contrast | Use semantic foreground and surface colours. Check text over sky, water and the moving boundary. The green impact labels and faint wheel values need particular attention. Compare Light and Dark at the same time and fill, then Increase Contrast, Reduce Transparency and Reduce Motion. Do not rely on hue alone. |

## Other routes and states to verify

This inventory assigns follow-up reviews. Only the eight simulator captures above provide new baseline evidence.

| Route or interruption | Retain and verify | Review |
| --- | --- | --- |
| Entry and navigation | First launch, resume, widget links, interrupted sheets and selected tab. Preserve draft and focus. | #327 |
| Today | Empty, first, in progress, reached, over goal, unknown, day rollover, failed refresh and announcements. Preserve accurate values and access to breakdowns. | #318–#320, #324, #329 |
| Add drink and recent menu | Both tab origins, long press, compact and expanded sheets, drink detail, preparation, unit systems, retained draft, disabled submission, cancel, repeat, missing catalogue, preparation and save failures. | #325, #326, #329, #377, #378 |
| Saved drink | Empty and populated list, detail, unknown estimates, preparation, Health issue badge, deletion confirmation, cleanup notice and failure. Preserve captured facts. | #328, #329 |
| Profile | Units, goal stepper, dismissal, failed unit or goal save, reminders on/off, denied notifications, scheduling failure and retry. | #330, #331 |
| Manage Data | Review scope, confirmation, cancellation and recovery for deleting all Watered data. The Debug action only deletes drinks. Distinguish local, synced and Apple Health outcomes. | #379 |
| Sync and Watch preferences | iCloud status and recovery, paired or absent Watch, categories, per-drink availability, catalogue failure and failed preference save. | #229, #331 |
| Apple Health | Permissions and system prompts, export status, issues list and empty state, retry, privacy and information. Use synthetic data for review. | #332, #341, #347 |
| Watch | Today, draft and Crown, confirm, cancel, save failure, history, dimmed state, Health and recovery. | #333, #339 |
| Glanceable surfaces | Watch circular complication, three widget families, empty, progress, tinted and unavailable states. | #334, #335 |

## Follow-up decisions and verification

Resolve personal details and the hard-coded FS button in #330, including a fallback when no initials are available.

Use #336 and #337 for integrated accessibility, device and performance checks. Review iPhone Duo on Today and Profile in 0.9 (#380, #381), then Add Drink and History in 1.0 (#382, #383).
