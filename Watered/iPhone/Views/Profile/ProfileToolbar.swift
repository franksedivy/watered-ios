//
//  ProfileToolbar.swift
//  Watered
//
//  Created by Frank Sedivy on 26/08/2026.
//

import SwiftUI

// MARK: - Profile Toolbar View
/// Provides the shared Profile toolbar button; the parent owns sheet presentation.
struct ProfileToolbar: ToolbarContent {
    @Environment(\.usesDevelopmentHistory) private var usesDevelopmentHistory
    @Environment(SharedHistoryWrites.self) private var history: SharedHistoryWrites?

    // MARK: - Actions
    /// Delegates opening Profile to the presenting screen.
    private let onOpenProfile: () -> Void
    
    // MARK: - Initialisation
    
    init(onOpenProfile: @escaping () -> Void) {
        self.onOpenProfile = onOpenProfile
    }
    
    // MARK: - Body
    var body: some ToolbarContent {
        let fetching = history?.isImporting == true
        let status = usesDevelopmentHistory ? "iCloud Development" : ""
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: onOpenProfile) {
                if fetching {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90.icloud.fill")
                } else if usesDevelopmentHistory {
                    Image(systemName: "exclamationmark.icloud")
                } else {
                    Image(systemName: "person.fill")
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")
            .accessibilityValue(fetching ? "Fetching drinks from iCloud" : status)
            .accessibilityHint("Opens Profile settings.")
            .accessibilityIdentifier("profileButton")
        }
    }
}

#Preview {
    NavigationStack {
        Color.blue
            .ignoresSafeArea()
            .navigationTitle(Text("Preview"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ProfileToolbar(onOpenProfile: {})
            }
    }
}
