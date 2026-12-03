// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import UIKit

/// "New note" and "New entry" when the app icon is long-pressed (Android's
/// app shortcuts), on by default: they show nothing from the journal, as
/// the app icon doesn't. Dynamic, so the Shortcuts setting can remove them.
enum QuickActions {
    static let toggle = PrivacyToggle(
        id: "quick_actions",
        title: "Shortcuts",
        does: "\"New note\" and \"New entry\" when you long-press the app icon.",
        leaves: "Nothing. They show only \"New note\" and \"New entry\", never anything from your journal.",
        who: "Anyone who long-presses the app icon sees them, as they can see the icon. A new note or entry opens after you unlock.",
        undo: "Turn it off here; they're removed from the app icon at once.",
        defaultOn: true,
        onAction: { QuickActions.apply(on: true) },
        offAction: { QuickActions.apply(on: false) }
    )

    static func apply(on: Bool = PrivacySettings().isOn(toggle)) {
        UIApplication.shared.shortcutItems = on ? [
            UIApplicationShortcutItem(
                type: CaptureRequest.note.rawValue, localizedTitle: "New note", localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "square.and.pencil")
            ),
            UIApplicationShortcutItem(
                type: CaptureRequest.entry.rawValue, localizedTitle: "New entry", localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "plus")
            ),
        ] : []
    }

    /// A quick action used: a removed one does nothing.
    @MainActor
    static func handle(_ item: UIApplicationShortcutItem) {
        guard PrivacySettings().isOn(toggle), let request = CaptureRequest(rawValue: item.type) else { return }
        CaptureRequests.shared.pending = request
    }
}

/// Receives quick actions, which reach a scene, not the app delegate.
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            Task { @MainActor in QuickActions.handle(item) }
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem) async -> Bool {
        await MainActor.run { QuickActions.handle(shortcutItem) }
        return true
    }
}
