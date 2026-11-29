//
//  AddDrinkSubmissionMethod.swift
//  Watered
//
//  Created by Frank Sedivy on 03/10/2026.
//

/// Identifies how a drink was submitted through the Add Drink sheet.
///
/// This describes a UI interaction, not the drink's persisted source or contents.
nonisolated enum AddDrinkSubmissionMethod: Equatable {
    /// The user confirmed the current form selections.
    case form

    /// The form was originally opened from the widget Add Drink link.
    case widget
    
    /// The user tapped a recent-drink shortcut.
    case recent
}
