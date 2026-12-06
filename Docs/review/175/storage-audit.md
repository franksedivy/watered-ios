# Storage audit — #175

Audited 5 December 2026 on `feature/175-watch-storage-foundation`, revision
`b211a0417ceb0fa7a01d730e72d195a8c241d0eb`. Context: [#175](https://github.com/franksedivy/watered-ios/issues/175), [#210](https://github.com/franksedivy/watered-ios/issues/210), and Health ownership [#215](https://github.com/franksedivy/watered-ios/issues/215).

## Implementation update — 6 December 2026

The audit below describes the original baseline. Subsequent work on this branch now
provides schema defaults, deterministic settings resolution, separate iPhone stores,
one-time copying and recoverable Health save/deletion/worker integration. Frank
reported successful Dev 15 and Air checks. See [current architecture](../../ARCHITECTURE.md#separate-local-stores-175)
and [verification](../../TESTING.md#watch-local-storage-preparation--6-december-2026-175-210).

The Watch now compiles the exact same three history models through `SharedHistorySchema`
and opens its own cloud-disabled sandbox container. Today remains sample-driven.
[Refreshed metadata](schema-metadata-current.txt) shows declaration defaults for all
required shared attributes, including settings. That output is generated on macOS;
compile success on iOS/watchOS is not runtime CloudKit compatibility evidence.
Watch startup also performs the default/optionality screen, without cloud access.
Health model sources are excluded from the Watch target.

Remaining: runtime evidence on watchOS, signed capabilities/development CloudKit
validation under separate authorization, production schema evolution limits and
remote deletion/account safety. No CloudKit or new App Group entitlement was added.
A future Watch widget needs its own Watch-local data access; same-name iPhone groups
do not share files across devices. Existing additive-only production evolution
constraints remain relevant and no production schema has been initialized here.

## Original audit outcome

The current local store must not simply be switched to CloudKit. Three models are candidates for shared data, but Health state shares their store today, settings lack schema defaults and deterministic duplicate handling, and save/deletion recovery depends on same-store transactions. This audit identifies a migration sequence; it does not enable sync or validate an upgrade.

The existing store remains authoritative and untouched. No entitlements, runtime models, configurations or user data were changed for this audit. Pending build-number/project changes and the move to `Watered/WateredWatchTests` are separate, preserved work.

## Inventory and compatibility

| Model | Intended ownership | Current evidence / obstacle |
| --- | --- | --- |
| `PersistentDrinkEntry` | Shared history | Generated metadata: required fields have declaration defaults; remaining fields are optional. No unique constraint or relationships. Preserve UUID, captured catalogue facts, unknown estimates, negative contributions and timestamps. `source` currently only represents manual entry; Watch provenance remains work. |
| `PersistentAppSettings` | Shared preferences | Generated metadata: all six fields are nonoptional with **no schema defaults**, including fields whose initializer supplies defaults. No unique constraint. Duplicate resolution and coherent goal representation need design and tests. |
| `PersistentHydrationGoalChange` | Shared history | Generated metadata: all five required fields have defaults. No unique constraint or relationships. Preserve event UUIDs and original goal history. |
| `PersistentHealthExport` | Device-local | Unique `identity`, frozen payloads, eligibility policy, retry/in-flight state and acknowledgements. Must never enter a cloud-backed configuration. |
| `PersistentHealthSyncPreference` | Device-local | Unique singleton ID, consent and enable date. Absence means disabled. Must never be restored as another device's consent. |

Sources: [primary configuration](../../../Watered/Watered/App/PrimaryStoreConfiguration.swift), [persistence models](../../../Watered/Watered/Persistence), [Health models](../../../Watered/Watered/Persistence/PersistentHealthExport.swift).

Apple documents that CloudKit-backed models cannot use unique constraints and relationships must be optional; CloudKit relationships are not guaranteed to update atomically. Production schemas have additive evolution constraints: record types/fields cannot simply be renamed or deleted. These constraints favour settling the shared model before production initialization. See [SwiftData sync](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) and [Core Data model requirements](https://developer.apple.com/documentation/coredata/creating-a-core-data-model-for-cloudkit).

Defaults/optionality are a compatibility screening result, not proof that CloudKit accepts the generated store model. The shared schema still requires platform-specific container/model validation. No CloudKit schema initialization was run: that operation writes records to the configured cloud environment.

## Current boundaries and risks

### Store identity and upgrade

`PrimaryStoreConfiguration` uses one unnamed app-sandbox store, explicitly `groupContainer: .none` and `cloudKitDatabase: .none`. The five models share it. `WateredApp` fails visibly if opening fails and does not delete/reset it. No `VersionedSchema` or `SchemaMigrationPlan` was found in the app sources.

Changing the configuration name, URL, model membership or entitlements can change store discovery or migration behaviour. A new empty store must never masquerade as successful recovery. Inventory the actual existing store location and model version in a controlled upgrade fixture before choosing destination URLs. Preserve the original store through any copy/validation failure.

### Settings restoration

[AppSettingsPersistence](../../../Watered/Watered/Persistence/AppSettingsPersistence.swift) chooses the first unsorted fetched settings record. It inserts defaults and initial goal history when no row exists. This handles local first launch, but does not establish a deterministic winner when multiple devices create defaults before restoration.

`updatedAt` alone does not identify a default versus an explicit preference, nor guarantee a coherent goal if amount and unit arrive independently. The current record has no explicit-user-intent marker. A policy must account for existing installations without guessing that a value equal to the default was never explicitly selected.

The phone view and [widget publisher](../../../Watered/Watered/WidgetSummary/WidgetPublicationCoordinator.swift) must consume the same resolved preference. Test all arrival orders, duplicate defaults, explicit edits during restoration, invalid records, ties and amount/unit coherence. Display-unit changes must continue to create no goal-history event. Do not solve this with a CloudKit-unsupported unique constraint or introduce a custom revision/conflict engine.

### Drink save and Health intent

[DrinkEntryPersistence](../../../Watered/Watered/Persistence/DrinkEntryPersistence.swift) inserts the drink and its creation-time eligible Health export intents into the same context, then commits once. Failure rolls back; in-memory success and success analytics follow persistence.

A store split invalidates that atomicity assumption. Before moving data, specify a recoverable save protocol with stable entry/intent identity, frozen creation-time eligibility and payloads, idempotent retry, and an explicit success boundary. A local durable staged operation is one candidate to evaluate, not an implemented decision. Recovery must neither lose an eligible export nor infer new eligibility from current consent or backfill historical drinks. Simulate failure before, between and after each durable write and reopen after each interruption.

### Deletion and Health cleanup

[HealthExportPersistence](../../../Watered/Watered/HealthExport/HealthExportPersistence.swift) uses `deletedAt` to hide drinks while potentially written Health samples are deleted. Completed cleanup purges the drink and its jobs. This is currently a local recovery mechanism, not a defined cross-device tombstone protocol.

After a split, local cleanup must survive the shared drink disappearing. Imported deletion must be reconciled with this device's outstanding Health work; another device's acknowledgement must not settle it. Define retained local cleanup identity/payloads and deletion ordering with #215 before enabling sync. Do not reuse the existing purge operation across stores without proving its recovery behaviour.

### Watch and widgets

The Watch is currently sample-driven, without a persistent container or CloudKit/Health entitlements. It does not yet validate shared schema membership, save/restart behaviour or migration. The eventual Watch store needs the same shared model contract, its own local store and a deliberate Health ownership policy.

The iPhone app has HealthKit and App Group entitlements, with no CloudKit entitlement. Its widget reads a locally published JSON summary; the App Group is not the primary database. Preserve successful-save-only publication and existing retry behaviour. A future Watch widget needs a Watch-local summary/access arrangement: an identically named App Group does not transport files between devices. CloudKit container identity/capabilities and both targets' configuration remain to be validated; do not use automatic cloud discovery as an incidental side effect of entitlement changes.

## Smallest safe implementation sequence

1. **Make schema ownership explicit without moving the store.** Introduce tested shared/local model allowlists, compose the existing five-model local schema from them, retain the existing configuration identity and explicit cloud opt-out. Assert Health entities cannot appear in the shared allowlist. This is the first focused implementation slice.
2. **Resolve settings compatibility and semantics.** Add suitable declaration defaults with upgrade coverage, then establish and test deterministic restoration and a coherent goal value/unit contract. Record how legacy settings and explicit edits are preserved before selecting any new representation.
3. **Prove split-store save and cleanup recovery.** Settle the Health handoff/deletion protocol, then build disk-backed fault-injection tests. This must precede changing the production store layout.
4. **Implement and validate an explicit upgrade.** Start from a populated five-entity legacy store, preserve identities and all captured facts, validate destination data before switching authority, and prove reopening after failure retries safely without reset, duplicate history or Health backfill. Include pending, in-flight, blocked, acknowledged and deletion jobs. Keep migration bookkeeping local.
5. **Validate both platform containers and Watch-local persistence.** Exercise Watch save failure/restart and the shared generated schema on supported SDKs. Then separately validate a development CloudKit environment and signed capabilities, before considering production sync.

## Verification and limits

A macOS executable compiled the **actual app model sources**, without replacement model stubs, and printed SwiftData `Schema.Attribute` optionality/default metadata for the three shared candidates. [Probe source](schema-probe.swift), [captured output](schema-metadata.txt). Environment: macOS 27.2.1 (26B131), Xcode 27.2 (27B52). Run from repository root:

```sh
xcrun swiftc -o /tmp/watered-175-schema Docs/review/175/schema-probe.swift \
  Watered/Watered/Persistence/PersistentAppSettings.swift \
  Watered/Watered/Persistence/PersistentHydrationGoalChange.swift \
  Watered/Watered/Persistence/PersistentDrinkEntry.swift \
  Watered/Watered/App/AppSettings.swift \
  Watered/Watered/Models/LiquidUnit.swift \
  Watered/Watered/Models/DrinkAmount.swift \
  Watered/Watered/Models/HydrationGoal.swift \
  Watered/Watered/Models/HydrationGoalChange.swift \
  Watered/Watered/Models/HydrationGoalSource.swift \
  Watered/Watered/Models/DrinkEntry.swift \
  Watered/Watered/Models/DrinkEntrySource.swift \
  Watered/Watered/Models/DrinkCatalogueSnapshot.swift \
  Watered/Watered/Models/CaffeineVariant.swift \
  Watered/Watered/Utilities/VolumeCalculation.swift
/tmp/watered-175-schema
```

This opens no persistent container and touches no user database. It is not an iOS/watchOS generated managed-object-model or CloudKit validation, migration test, simulator suite or physical-device test.

Existing tests were **reviewed, not rerun**: `AppSettingsPersistenceTests` covers local settings/history, rollback and disk reopening; `AlcoholStoreUpgradeTests` covers a narrower additive drink-model upgrade; `HealthExportTests` covers local atomic rollback, frozen retry state, deletion and disk recovery. None establishes the proposed full split-store upgrade, cross-device settings restoration or Watch persistence. Agent simulator suites remain hosted-CI work under the repository guard.

Issue #175 remains incomplete. This records the audit and current compatibility obstacles; generated model validation on both platforms, migration/recovery, deterministic duplicate preferences, structural Health exclusion, and Watch persistence acceptance still need implementation/evidence. Production sync remains disabled. No issue completion, commit or PR is implied by this report.

## Final preparation review

See [schema and capabilities review](schema-capabilities-review.md) for the
6 December source/configuration inventory, proposed capabilities plan and acceptance
limitations. It does not enable cloud sync or declare #175 complete.
