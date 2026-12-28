//
//  DrinkSubmissionHanlderTests.swift
//  Watered
//
//  Created by Frank Sedivy on 03/10/2026.
//

import Foundation
import Testing
@testable import Watered

@MainActor
struct DrinkSubmissionHandlerTests {
    // GIVEN existing history and a form, recent or widget submission,
    // WHEN the save fails and the same entry is retried,
    // THEN only the successful save adds the entry and reports its logging method once.
    @Test(arguments: [
        (AddDrinkSubmissionMethod.form, AnalyticsEvent.DrinkLoggingMethod.form),
        (.recent, .recent),
        (.widget, .widget)
    ])
    func retryCommitsOnceBeforeReportingSuccess(
        method: AddDrinkSubmissionMethod, expected: AnalyticsEvent.DrinkLoggingMethod
    ) throws {
        let existingEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1_000)
        )
        let submittedEntry = DrinkEntryFixture.make(
            drinkID: "latte",
            drinkName: "Coffee",
            hydrationRule: .ratio(0.99),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date(timeIntervalSince1970: 2_000)
        )
        let store = WateredStore(entries: [existingEntry])
        let analytics = RecordingAnalyticsClient()
        let handler = DrinkSubmissionHandler(store: store, analytics: analytics)
        var attempts: [UUID] = []
        func save(_ entry: DrinkEntry) throws {
            #expect(store.entries.map(\.id) == [existingEntry.id])
            #expect(analytics.events.isEmpty)
            attempts.append(entry.id)
            if attempts.count == 1 { throw TestSaveError.failed }
        }

        #expect(throws: TestSaveError.failed) {
            try handler.submit(submittedEntry, method: method, save: save)
        }
        #expect(attempts == [submittedEntry.id])
        #expect(store.entries.map(\.id) == [existingEntry.id])
        #expect(analytics.events.isEmpty)

        try handler.submit(submittedEntry, method: method, save: save)
        #expect(attempts == [submittedEntry.id, submittedEntry.id])
        #expect(store.entries.map(\.id) == [existingEntry.id, submittedEntry.id])
        #expect(analytics.events == [.drinkAdded(method: expected)])
    }
}

/// Collects analytics events in memory for test assertions.
@MainActor
private final class RecordingAnalyticsClient: AnalyticsClient {
    private(set) var events: [AnalyticsEvent] = []

    func track(_ event: AnalyticsEvent) {
        events.append(event)
    }
}

/// Provides a predictable save failure for submission tests.
private enum TestSaveError: Error, Equatable {
    case failed
}
