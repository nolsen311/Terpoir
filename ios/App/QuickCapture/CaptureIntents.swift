// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import AppIntents
import Combine
import Foundation

// Compiled into the app and the widget extension. The intents only open
// the app; their perform() runs in the app, which then shows a new note or
// a new entry. They are hidden from Shortcuts, Spotlight and Siri
// suggestions (docs/design-decisions.md, "Quick capture": voice assistants
// are a separate opt-in), and carry nothing from the journal.

/// What a quick-capture surface asked for.
enum CaptureRequest: String {
    case note
    case entry
}

/// Where a request waits until the journal is open to take it.
@MainActor
final class CaptureRequests: ObservableObject {
    static let shared = CaptureRequests()
    @Published var pending: CaptureRequest?
}

struct NewNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "New note"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureRequests.shared.pending = .note
        return .result()
    }
}

struct NewEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "New entry"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureRequests.shared.pending = .entry
        return .result()
    }
}
