//
//  TodayAppearance.swift
//  Watered
//
//  Created by Frank Sedivy on 29/08/2026.
//

import SwiftUI
import LiquidOSurface

// MARK: - Today Appearance
/// Provides Today’s screen spacing and mode-specific backgrounds independently of hydration calculations.
struct TodayAppearance {
    let screenHorizontalPadding: CGFloat = 16
    
    /// Uses the empty-state background only for empty mode; all logged-drink modes share the active background.
    func backgroundGradient(for mode: TodayScreenMode, scheme: ColorScheme) -> LinearGradient {
        switch mode {
        case .empty:
            return emptyBackgroundGradient
        
        case .firstDrink, .inProgress, .goalReached:
            return scheme == .dark ? nightSky : activeBackgroundGradient
        }
    }
    
    func liquidStyle(for scheme: ColorScheme) -> LiquidStyle {
        LiquidStyle(tint: scheme == .dark ? Color(red: 0.02, green: 0.30, blue: 0.51)
                                          : Color(red: 0.22, green: 0.74, blue: 0.97))
    }

    private let nightSky = LinearGradient(
        colors: [Color(red: 0.04, green: 0.12, blue: 0.21), Color(red: 0.10, green: 0.22, blue: 0.32)],
        startPoint: .top, endPoint: .bottom
    )

    private let activeBackgroundGradient = LinearGradient(
        colors: [
            Color(red: 128.0 / 255.0, green: 195.0 / 255.0, blue: 243.0 / 255.0),
            Color(red: 0.86, green: 0.94, blue: 0.98)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
    
    private let emptyBackgroundGradient = LinearGradient(
        colors: [
            Color(red: 226.0 / 255.0, green: 196.0 / 255.0, blue: 84.0 / 255.0),
            Color(red: 211.0 / 255.0, green: 166.0 / 255.0, blue: 41.0 / 255.0)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}
