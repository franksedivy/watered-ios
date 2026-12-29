//
//  AnalyticsEvent.swift
//  Watered
//
//  Created by Frank Sedivy on 02/10/2026.
//

/// Defines the product interactions Watered can report through its analytics boundary.
///
/// Events contain only explicitly allowed properties. Creating an event does not log, persist, or transmit it.
///
/// - Important: Do not include user identifiers, drink records or health data.
nonisolated enum AnalyticsEvent: Equatable {

    /// The user opened the Add Drink sheet
    case addDrinkOpened
    
    /// The user opened Apple Health permissions. No permission or Health properties.
    case appleHealthPermissionsOpened

    /// The user tapped Review permissions, independent of grants or request outcome.
    case appleHealthPermissionsReviewTapped

    /// Profile successfully changed sync from off to on. No permission or Health properties.
    /// Counts enablement actions, not unique people or successful Health exports.
    case appleHealthSyncEnabled
    case appleHealthDeletionNoticeFallback

    /// An explicit enable or retry activated the daily routine. No permission or schedule properties.
    case dailyRemindersEnabled

    /// A drink was successfully saved.
    ///
    /// - Parameter method: Whether the user submitted the form or tapped a recent drink.
    case drinkAdded(method: DrinkLoggingMethod)
    
    /// Identified the interaction used to log a drink, not the drink's contents.
    nonisolated enum DrinkLoggingMethod: String {
        /// The user submitted the Add Drink form.
        case form

        /// The user saved a form originally started by the widget Add Drink link.
        case widget
        
        /// The user tapped a recent drink to add it immediately.
        case recent
    }
}
