# Schema and capabilities review — #175 / #210

Reviewed 6 December 2026 at `3df8e36839109b746fbc9c6bdc17502a455ff19d`.
This is a repository/source and Apple documentation review. It changes no app code,
entitlements, signing profiles, portal records or CloudKit environment. The local
build counter is unrelated and remains untouched by this review.

## Generated-model follow-up

The [runtime inspection](core-data-model-inspection.md) now records matching generated
Core Data models on iOS 27.2 and watchOS 27.2 simulators: 3 entities, 33 attributes,
required defaults, no unique constraints/relationships and no Health entities. This
completes the generated-model inspection, while live CloudKit and
signed-capability limits remain. No cloud configuration was changed.

## Conclusion

The local preparation has evidence for shared model membership, declaration defaults,
separate Health ownership, safe local saving/recovery and the one-time iPhone copy.
It is not yet evidence that CloudKit accepts the generated managed-object model or
that remote imports/deletions are safe. Do not enable sync by changing `.none` alone.

## Schema evidence

| Check | Result and limit |
| --- | --- |
| Shared membership | `SharedHistorySchema.models` contains only drink entries, settings and goal changes; both targets compile these same source files. |
| Required values | [Current metadata](schema-metadata-current.txt) shows defaults on required attributes and optional captured estimates. Generated on macOS with Xcode 27.2; not a cloud schema export. |
| Constraints/relationships | Source review finds no unique constraints, relationships, cross-store references or deny deletion rules in these three models. Health's unique identities remain in a separate local schema. |
| Runtime screen | Watch opening checks attribute default/optionality metadata. The diagnostic exercises opening and synthetic persistence on Watch; user reported success. It does not inspect every Core Data attribute type or constraint. |
| History fidelity | Disk tests and the diagnostic retain identities, timestamps and captured facts, including unknown/negative estimates. No catalogue recalculation during copying. |
| Settings | Whole-record deterministic selection prefers explicit edits over defaults. Concurrent cloud field merging of one existing settings record remains unproved; amount/unit coherence must be tested before sync acceptance. |
| Evolution | Retain stable entity/property names and types before production promotion. No production CloudKit schema has been initialized by this work. Local copy tests do not prove cloud schema evolution. |

Apple documents unsupported unique constraints, optional/inverse relationship rules,
cross-configuration relationship restrictions and unsupported attribute types in
[Core Data model requirements](https://developer.apple.com/documentation/coredata/creating-a-core-data-model-for-cloudkit).
The generated Core Data inspection covers the structures actually used on both
platforms. It does not initialize or validate a server-side CloudKit schema.

## Current configuration inventory

| Target/store | Current configuration | Future plan, not applied |
| --- | --- | --- |
| iPhone `com.franksedivy.wateredapp-ios` history | Explicit sandbox `WateredStores-v1/history.store`, shared schema, CloudKit `.none` | Explicit private CloudKit container, retain local URL and validate existing-data upload with synthetic fixtures first. |
| iPhone Health | Separate `health.store`, only consent/jobs/retries/acks, `.none` | Remain local under all cloud capability changes. |
| Watch `com.franksedivy.wateredapp-ios.watchkitapp` | Named sandbox `WatchHistory`, same shared schema, group discovery `.none`, cloud `.none` | Same private cloud container as phone, direct Watch access, separate device-local file. |
| Debug diagnostic | Separate `WatchStorageDiagnostic-v1/synthetic.store`, `.none` | Remain local and Debug-only; never initialize cloud using this store. |
| iPhone widget | Existing `group.com.franksedivy.wateredapp-ios`, local JSON summary | Keep local publication; no direct cloud database needed for this boundary. |
| Future Watch widget | No target/storage capability added here | Watch-local summary/access; iPhone App Group does not transport files to Watch. |

The iPhone entitlement file currently declares HealthKit and the widget App Group.
The widget declares that App Group and file protection. Neither declares CloudKit.
The Watch has no configured entitlement file; its project declares independent
operation, but that does not establish provisioned cloud access. No remote-notification
background mode is configured in the inspected source. Signed profile entitlements
and Developer Portal container associations were not inspected.

## Capabilities plan for separately authorized cloud work

1. Inspect the team's existing CloudKit containers before selecting an identifier;
   do not invent or silently create one. Associate both application identifiers with
   the same intended container and explicitly select its private database in history
   configurations. Keep Health, diagnostics and widgets opted out.
2. Configure iCloud/CloudKit and the applicable remote-notification background
   capability for each target through Xcode; regenerate development signing profiles
   and inspect the resulting signed entitlements on both devices. Validate the Watch
   capability setup on its target rather than copying iPhone plist keys blindly.
3. Inspect the generated managed-object models and initialize only a development
   cloud schema using isolated synthetic data. Read back the resulting schema and
   verify Health entities are absent. This is a cloud write and was not done here.
4. Under #176/#215, validate same-account import, direct Watch upload without phone
   relay, duplicate delivery, preferences, remote deletion and local Health ownership.
   Under #177, validate account/unavailable-cloud recovery and honest status.
5. Promote a schema to production only under separate release authorization after
   acceptance. Development initialization and production promotion are distinct.

Apple's [SwiftData sync guide](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices)
specifies iCloud and remote-notification background capabilities, explicit container
selection, cloud opt-out and development schema initialization. Its production schema
rules require planning for additive evolution. Initialization uploads temporary schema
records; it is not a read-only validation operation.

Apple documents [direct CloudKit access on Watch](https://developer.apple.com/documentation/watchos-apps/keeping-your-watchos-app-s-content-up-to-date)
and lists [watchOS CloudKit capability support](https://developer.apple.com/help/account/reference/supported-capabilities-watchos/).
This supports the architecture choice, not a claim that Watered's signed configuration,
background scheduling or standalone upload has passed device testing.

## Acceptance reconciliation (review only)

| #175 criterion | Available evidence / remaining action |
| --- | --- |
| Generated compatibility evidence and limits | Defaults metadata, source constraints review and documented limits exist. Generated managed-object-model inspection passed on both simulator platforms; cloud acceptance remains outstanding. |
| Existing-store upgrade and recovery | Automated copy/save/deletion/worker tests; Dev 15 and Air user checks. Exact installed build/OS not captured; controlled fault injection is not physical mid-write termination. |
| Duplicate/default/concurrent preferences | Deterministic local cases covered; same-record cloud field merging unverified. Keep this limitation explicit rather than calling it cloud conflict validation. |
| Health excluded from synced models | Explicit allowlist and separate containers; ownership tests. No synced configuration exists yet. |
| No production sync | All stores `.none`, no cloud entitlement changes. |
| Both targets/configurations/entitlements plan | Same sources compile; configuration inventory and plan above. Provisioned capability and cloud initialization evidence absent. |
| Watch restart/save failure; iPhone upgrade | Synthetic Watch diagnostic reported good after save/relaunch/failure/retry; phone upgrade reported good on both devices. Hosted diagnostic CI pending at review time. |
| Watch widget local access | Explicitly documented Watch-local boundary; actual widget implementation belongs to #217. |

Do not close #175 from this review alone. Next reconcile the ticket with CI and
device evidence. Explicitly agree which live
cloud validations move to #176 before treating the broader wording as satisfied.
Full catalogue logging remains #213; this review does not claim the Watch currently
bundles or saves the full catalogue. No custom sync/conflict engine is proposed.
