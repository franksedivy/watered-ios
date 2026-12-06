# Generated Core Data model inspection — #175 / #210

6 December 2026, `feature/175-watch-storage-foundation`, model sources at
`3df8e36839109b746fbc9c6bdc17502a455ff19d`. Probe and evidence were produced as working-tree additions
on that revision; pre-existing review documentation and build-counter changes were
preserved. No runtime application code or entitlements changed.

## Result

The actual shared SwiftData types generated matching Core Data metadata on both
simulator platforms using `NSManagedObjectModel.makeManagedObjectModel(for:)`.

| Runtime | Device | Result |
| --- | --- | --- |
| iOS 27.2, build 24B8117 | iPhone Air simulator | 3 entities, 33 attributes; inspection completed |
| watchOS 27.2, build 24S118 | Apple Watch Series 12 (42mm) simulator | Same normalized model metadata; inspection completed |

Toolchain: Xcode 27.2 (27B52), corresponding simulator SDKs 27.2, arm64 simulator
executables with deployment target 27.0. These are runtime metadata probes, not an
XCTest/Swift Testing simulator suite, signed-device check or live CloudKit test.
No CI runner guard was changed or bypassed. Both simulators were already booted.

- Exactly `PersistentAppSettings` (7 attributes), `PersistentDrinkEntry` (21), and
  `PersistentHydrationGoalChange` (5). No Health model is present.
- All three have zero uniqueness constraints and zero relationships. Therefore no
  cross-store relationship, missing inverse or deny deletion rule exists here.
- Every required attribute has a generated default. Optional captured facts retain
  optionality, including unknown estimates. No attribute is transient.
- Generated types are integer64 (300), double (500), string (700), boolean (800),
  date (900) and UUID (1100), using `NSAttributeType` raw values. No undefined,
  object-ID or transformable attribute appears.
- A comparison of sorted output after the platform/OS header matched exactly.
  Default *presence*, not default value equality, is compared; UUID/date defaults
  naturally vary when models are generated. Version hashes and cloud record mappings
  were not compared.

Raw evidence: [iOS](core-data-model-ios.txt), [watchOS](core-data-model-watchos.txt).
Probe: [source](core-data-model-probe.swift), [actual model source list](core-data-model-sources.txt).
The executable creates model metadata only: no ModelContainer, persistent store,
CloudKit container, initialization, or user data access. It prints static schema
structure, never saved drink facts or identifiers.

## Reproduction

Run from repository root, using the intended Xcode selection:

```sh
xcrun swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target arm64-apple-ios27.0-simulator \
  @Docs/review/175/core-data-model-sources.txt -o /tmp/watered-175-model-ios
xcrun swiftc -sdk "$(xcrun --sdk watchsimulator --show-sdk-path)" \
  -target arm64-apple-watchos27.0-simulator \
  @Docs/review/175/core-data-model-sources.txt -o /tmp/watered-175-model-watch
xcrun simctl spawn E832F1AD-5F46-4FA5-B30C-6684180978F0 /tmp/watered-175-model-ios
xcrun simctl spawn 1E08C7F2-0555-4D60-8B94-C0A528CE4FE2 /tmp/watered-175-model-watch
```

The UUIDs identify this session's already-booted simulators; select matching devices
if reproducing elsewhere. Compiler invocations returned zero. They emitted a macOS
sysroot warning from the toolchain while targeting simulator; `xcrun vtool -show-build`
confirmed IOSSIMULATOR and WATCHOSSIMULATOR respectively, SDK 27.2, minimum OS 27.0.
Both executables then ran successfully on their respective simulator runtime, with
the platform/OS headers captured above. This is not a macOS result relabelled as iOS.

## Acceptance impact and limits

This supplies generated Core Data model evidence for both platforms beyond the older
SwiftData attribute probe. The local checks found none of the unsupported structures
covered by this inspection. Apple documents model compatibility requirements in
[Creating a Core Data Model for CloudKit](https://developer.apple.com/documentation/coredata/creating-a-core-data-model-for-cloudkit).

It does not initialize a development schema or prove server acceptance, provisioned
entitlements, account behaviour, import conflict semantics, direct Watch cloud access,
remote deletion or production evolution. Those limitations remain in the
[capabilities review](schema-capabilities-review.md). All app/diagnostic configurations
still explicitly disable cloud sync. No portal writes, PR, issue closure or production
schema change is part of this inspection.
