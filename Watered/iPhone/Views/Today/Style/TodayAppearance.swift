//
//  TodayAppearance.swift
//  Watered
//
//  Created by Frank Sedivy on 29/08/2026.
//

import SwiftUI

// MARK: - Today Appearance
/// Early morning colours for Today, independent of the current hydration state.
struct TodayAppearance {
    let screenHorizontalPadding: CGFloat = 16

    let sky = LinearGradient(
        colors: [
            Color(red: 0x87 / 255.0, green: 0xC7 / 255.0, blue: 0xEA / 255.0),
            Color(red: 0xDC / 255.0, green: 0xEF / 255.0, blue: 0xF8 / 255.0)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}
