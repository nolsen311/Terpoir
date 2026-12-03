// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import UIKit
import XCTest
@testable import Terpoir

@MainActor
final class QuickCaptureTests: XCTestCase {
    func testTheIntentsOnlyOpenTheAppAndStayOutOfSiriAndShortcuts() async throws {
        XCTAssertTrue(NewNoteIntent.openAppWhenRun)
        XCTAssertTrue(NewEntryIntent.openAppWhenRun)
        XCTAssertFalse(NewNoteIntent.isDiscoverable)
        XCTAssertFalse(NewEntryIntent.isDiscoverable)
        _ = try await NewEntryIntent().perform()
        XCTAssertEqual(CaptureRequests.shared.pending, .entry)
        CaptureRequests.shared.pending = nil
    }

    func testQuickActionsShowNothingButTheTwoAndGoWhenTurnedOff() {
        XCTAssertTrue(QuickActions.toggle.defaultOn)
        QuickActions.apply(on: true)
        XCTAssertEqual(UIApplication.shared.shortcutItems?.map(\.localizedTitle), ["New note", "New entry"])
        XCTAssertEqual(UIApplication.shared.shortcutItems?.map(\.type), ["note", "entry"])
        QuickActions.apply(on: false)
        XCTAssertEqual(UIApplication.shared.shortcutItems?.count ?? 0, 0)
        QuickActions.apply(on: true)
    }
}
