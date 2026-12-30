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
    // MARK: - Actions
    /// Delegates opening Profile to the presenting screen.
    private let onOpenProfile: () -> Void
    
    // MARK: - Initialisation
    
    init(onOpenProfile: @escaping () -> Void) {
        self.onOpenProfile = onOpenProfile
    }
    
    #if DEBUG
    private var onFrame: ((CGRect) -> Void)?

    init(onOpenProfile: @escaping () -> Void, onFrame: @escaping (CGRect) -> Void) {
        self.onOpenProfile = onOpenProfile
        self.onFrame = onFrame
    }
    #endif

    // MARK: - Body
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: onOpenProfile) {
                Text("FS")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")
            .accessibilityHint("Opens Profile settings.")
            .accessibilityIdentifier("profileButton")
            #if DEBUG
            .onGeometryChange(for: CGRect.self) { proxy in
                let frame = proxy.frame(in: .global)
                // The toolbar can report just the label inside the glass button.
                let side = max(44, min(frame.width, frame.height))
                return CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
            } action: { frame in
                onFrame?(frame)
            }
            #endif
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
