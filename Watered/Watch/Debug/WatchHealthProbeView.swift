#if DEBUG
import HealthKit
import SwiftUI

/// Manual Debug checks on Watch and simulator. Opening this view never prompts or writes a sample.
struct WatchHealthProbeView: View {
    @Environment(\.scenePhase) private var phase
    private let probe = WatchHealthProbe.shared
    @State private var pending: HealthWriteType?
    @State private var showPrevious = false

    private var displayedSamples: [HealthProbeSample] {
        #if targetEnvironment(simulator)
        probe.samples
        #else
        probe.samples.filter { ($0.session != HealthProbeSample.currentSession) == showPrevious }
        #endif
    }

    var body: some View {
        List {
            Section {
                #if targetEnvironment(simulator)
                Text("Simulator Health store")
                #endif
                Text("Test samples appear in Apple Health only. Remove them here after checking your iPhone.")
                Button("Request write access") {
                    Task { await probe.permissions.requestAuthorizationFromUserAction() }
                }
                if probe.permissions.requestError != nil {
                    Text("Access request failed.")
                }
                Button("Refresh permissions") { probe.refresh() }
            }
            Section("Write one sample") {
                ForEach(HealthWriteType.allCases, id: \.self) { type in
                    let status = probe.permissions.statuses[type] ?? .unknown
                    Button {
                        pending = type
                    } label: {
                        VStack(alignment: .leading) {
                            Text(label(type))
                            Text(String(describing: status)).font(.caption2)
                        }
                    }
                    .disabled(status != .authorized || !probe.loaded)
                }
                Text(probe.message)
            }
            Section(showPrevious ? "Previous samples" : "Test samples") {
                if probe.loaded && displayedSamples.isEmpty {
                    Text("No test samples")
                }
                ForEach(displayedSamples) { sample in
                    VStack(alignment: .leading) {
                        Text(label(sample.type))
                        Text(sample.date.formatted(date: .numeric, time: .standard))
                        Text(String(sample.id.uuidString.prefix(8)))
                        if let count = sample.deletionCount {
                            Text(count == 0 ? "No local match. Check iPhone." : "Deleted locally: \(count)")
                        } else {
                            Text(sample.acknowledged ? "Saved locally" : "Write unconfirmed")
                        }
                        Button("Verify sample") {
                            Task { await probe.verify(sample) }
                        }
                        .buttonStyle(.bordered)
                        if let result = probe.results[sample.id] {
                            Text(result).fixedSize(horizontal: false, vertical: true)
                        }
                        Button("Delete test sample", role: .destructive) {
                            Task { await probe.delete(sample) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.caption)
                }
            }
            #if !targetEnvironment(simulator)
            if probe.samples.contains(where: { $0.session != HealthProbeSample.currentSession }) {
                Button(showPrevious ? "Show current samples" : "Show previous samples") {
                    showPrevious.toggle()
                }
            }
            #endif
            if let earliest = probe.earliest {
                Text("Earliest Watch sample date: \(earliest.formatted())")
            }
        }
        .navigationTitle("Health test")
        .disabled(probe.busy || probe.permissions.isRequesting)
        .onChange(of: phase, initial: true) { _, value in
            if value == .active { probe.refresh() }
        }
        .confirmationDialog("Save a real Apple Health sample?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { type in
            Button("Save " + label(type)) {
                showPrevious = false
                Task { await probe.write(type) }
            }
        }
    }

    private func label(_ type: HealthWriteType) -> String {
        switch type {
        case .water: "Water · 213 ml"
        case .caffeine: "Caffeine · 37 mg"
        case .alcohol: "Alcohol · 0.93 drinks"
        }
    }
}

// MARK: - Manual operations

@MainActor
@Observable
private final class WatchHealthProbe {
    // Keep one writer if navigation changes while HealthKit is responding.
    static let shared = WatchHealthProbe()
    let permissions: HealthAuthorizationController
    private let client: AppleHealthKitClient
    private let store = HKHealthStore()
    private(set) var results: [UUID: String] = [:]
    private(set) var samples: [HealthProbeSample] = []
    @ObservationIgnored private var checkingEarliest = false
    private(set) var earliest: Date?
    private(set) var busy = false
    private(set) var loaded = false
    private(set) var message = "Each tap asks for confirmation."

    private init() {
        let client = AppleHealthKitClient()
        self.client = client
        permissions = HealthAuthorizationController(client: client)
    }

    @concurrent private static func earliestDate(in store: HKHealthStore) async -> Date? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        return store.earliestPermittedSampleDate()
    }

    func refresh() {
        permissions.refreshAuthorization()
        if !checkingEarliest {
            checkingEarliest = true
            Task {
                earliest = await Self.earliestDate(in: store)
                checkingEarliest = false
            }
        }
        guard !loaded else { return }
        do {
            let url = try fileURL()
            if FileManager.default.fileExists(atPath: url.path) {
                samples = try JSONDecoder().decode([HealthProbeSample].self, from: Data(contentsOf: url))
            }
            loaded = true
            message = "Each tap asks for confirmation."
        } catch {
            message = "Cannot open test records. Writes disabled."
        }
    }

    func write(_ type: HealthWriteType) async {
        guard loaded, !busy else { return }
        busy = true
        defer { busy = false }
        guard await permissions.currentAuthorization(for: type) == .authorized else { return }
        let sample = HealthProbeSample(type: type)
        do {
            let specification = try sample.specification()
            // Persist identity before HealthKit I/O so an interrupted write can still be cleaned up.
            try persist([sample] + samples)
            try await client.save(specification)
            var updated = samples
            updated[0].acknowledged = true
            try persist(updated)
            message = "Saved. Check Apple Health."
        } catch {
            message = "Write unconfirmed. Check Health before repeating."
        }
    }

    /// Query only on demand. A local match says nothing about delivery to iPhone.
    func verify(_ sample: HealthProbeSample) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        guard await permissions.currentAuthorization(for: sample.type) == .authorized else {
            results[sample.id] = "Check Watch write access."
            return
        }
        results[sample.id] = "Checking Watch…"
        do {
            let expected = try HealthSampleFactory.makeSample(from: sample.specification())
            let defaultSource = HKSource.default()
            let defaultFilter = HKQuery.predicateForObjects(from: defaultSource)
            var sampleFilter: NSPredicate?
            var lines: [String] = []
            var comparison: [String] = []
            func run(_ check: HealthProbeSample.Check, label: String, source: NSPredicate) async {
                let predicate = sample.predicate(for: check, appSource: source)
                let query = HKSampleQueryDescriptor(
                    predicates: [.quantitySample(type: expected.quantityType, predicate: predicate)],
                    sortDescriptors: [], limit: 2)
                let outcome: String
                do {
                    let matches = try await query.result(for: store)
                    let verification = try sample.verify(matches)
                    if check == .identifier, verification == .matched, let match = matches.first {
                        sampleFilter = HKQuery.predicateForObjects(from: match.sourceRevision.source)
                        comparison = sourceComparison(match.sourceRevision, against: defaultSource)
                    }
                    outcome = switch verification {
                    case .matched: "1 verified"
                    case .missing: "0 visible"
                    case .multiple: "2+ visible"
                    case .mismatch: "1 differs"
                    }
                } catch {
                    let failure = error as NSError
                    outcome = "Error (\(failure.domain) \(failure.code))"
                }
                lines.append("\(label): \(outcome)")
            }
            await run(.identifier, label: "Sync ID", source: defaultFilter)
            await run(.sourceAndTime, label: "Source + time", source: defaultFilter)
            await run(.combined, label: "Combined", source: defaultFilter)
            if let sampleFilter {
                await run(.combined, label: "Actual source + ID", source: sampleFilter)
            } else {
                lines.append("Actual source + ID: skipped (no verified source)")
            }
            results[sample.id] = (lines + comparison).joined(separator: "\n")
        } catch {
            let failure = error as NSError
            results[sample.id] = "Check failed (\(failure.domain) \(failure.code))."
        }
    }

    /// Show source attribution only for a verified test sample. Keep it off disk and out of logs.
    private func sourceComparison(_ revision: HKSourceRevision, against current: HKSource) -> [String] {
        let actual = revision.source
        let sameID = actual.bundleIdentifier == current.bundleIdentifier
        return [
            "",
            "Sources equal: \(actual.isEqual(current) ? "Yes" : "No")",
            "Bundle IDs match: \(sameID ? "Yes" : "No")",
            "",
            "Sample source",
            actual.name,
            actual.bundleIdentifier,
            "Version: \(revision.version ?? "Unknown")",
            "Product: \(revision.productType ?? "Unknown")",
            "",
            "Default source",
            current.name,
            current.bundleIdentifier
        ]
    }

    /// Resolve the source afresh. A missing or ambiguous match never authorises a broader delete.
    func delete(_ sample: HealthProbeSample) async {
        guard !busy, let index = samples.firstIndex(where: { $0.id == sample.id }) else { return }
        busy = true
        defer { busy = false }
        guard await permissions.currentAuthorization(for: sample.type) == .authorized else {
            results[sample.id] = "Not deleted. Check Watch write access."
            return
        }
        results[sample.id] = "Checking before deletion…"
        do {
            let expected = try HealthSampleFactory.makeSample(from: sample.specification())
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: expected.quantityType, predicate: sample.identityPredicate)],
                sortDescriptors: [], limit: 2)
            let matches = try await query.result(for: store)
            guard try sample.verify(matches) == .matched, let match = matches.first else {
                results[sample.id] = matches.isEmpty
                    ? "No visible match. Nothing deleted."
                    : "Unexpected or multiple samples. Nothing deleted."
                return
            }
            let source = match.sourceRevision.source
            guard HealthProbeSample.permitsDeletion(sourceID: source.bundleIdentifier,
                appID: Bundle.main.bundleIdentifier,
                companionID: Bundle.main.object(forInfoDictionaryKey: "WKCompanionAppBundleIdentifier") as? String)
            else {
                results[sample.id] = "Unexpected source. Nothing deleted."
                return
            }
            let filter = sample.predicate(for: .combined, appSource: HKQuery.predicateForObjects(from: source))
            let count = try await store.deleteObjects(of: expected.quantityType, predicate: filter)
            var updated = samples
            updated[index].deletionCount = count
            try persist(updated)
            results[sample.id] = nil
            message = "Local matches: \(count). Check iPhone."
        } catch {
            let failure = error as NSError
            results[sample.id] = "Deletion unconfirmed (\(failure.domain) \(failure.code))."
        }
    }

    // MARK: - Local test identities

    private func fileURL() throws -> URL {
        var folder = URL.applicationSupportDirectory.appending(path: "HealthProbe")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder.appending(path: "samples.json")
    }

    private func persist(_ updated: [HealthProbeSample]) throws {
        try JSONEncoder().encode(updated).write(to: fileURL(), options: [.atomic, .completeFileProtection])
        samples = updated
    }
}
#endif
