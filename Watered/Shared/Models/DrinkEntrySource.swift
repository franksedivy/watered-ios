//
//  DrinkEntrySource.swift
//  Watered
//
//  Created by Frank Sedivy on 05/09/2026.
//

import Foundation

// MARK: - Drink Entry Source
/// Records a drink entry’s origin using a persisted raw value.
/// Describes where the user logged a drink. Health ownership stays device-local.
nonisolated enum DrinkEntrySource: String, Codable {
    /// Earlier records have no evidence of the originating device.
    case manual
    case iPhone = "iphone"
    case appleWatch = "appleWatch"

    var displayName: String {
        switch self {
        case .manual: "Manual"
        case .iPhone: "iPhone"
        case .appleWatch: "Apple Watch"
        }
    }
}
