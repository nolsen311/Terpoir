// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

@MainActor
final class PrivacyPresetTests: XCTestCase {
    func testMostPrivateIsEveryDefaultAndYoloRelaxesOnlyItsList() {
        for toggle in PrivacyPresets.toggles {
            XCTAssertEqual(PrivacyPresets.mostPrivate.wants(toggle), toggle.defaultOn, toggle.id)
        }
        let yolo = PrivacyPresets.yolo
        XCTAssertTrue(yolo.wants(InsightsToggle.toggle))
        XCTAssertTrue(yolo.wants(SpotWatch.promptsToggle))
        // Screen protection is relaxed by turning it off.
        XCTAssertFalse(yolo.wants(ScreenProtection.toggle))
        // "Notify me" stays the user's own choice, at its private state.
        XCTAssertFalse(yolo.wants(SpotWatch.notifyToggle))
        XCTAssertTrue(ScreenProtection.toggle.defaultOn)
        // Every toggle YOLO Mode names is one presets set.
        let ids = Set(PrivacyPresets.toggles.map(\.id))
        XCTAssertTrue(yolo.relaxed.isSubset(of: ids))
    }

    func testThePresetShownMatchesTheTogglesAndChangesListWhatMoves() {
        var states: [String: Bool] = [:]
        let isOn: (PrivacyToggle) -> Bool = { states[$0.id] ?? $0.defaultOn }
        XCTAssertEqual(PrivacyPresets.current(isOn: isOn)?.id, "most_private")
        states[ShowNearby.toggle.id] = true
        XCTAssertNil(PrivacyPresets.current(isOn: isOn))
        let changes = PrivacyPresets.changes(to: PrivacyPresets.mostPrivate, isOn: isOn)
        XCTAssertEqual(changes.off.map(\.id), [ShowNearby.toggle.id])
        XCTAssertTrue(changes.on.isEmpty)
        for toggle in PrivacyPresets.toggles { states[toggle.id] = PrivacyPresets.yolo.wants(toggle) }
        XCTAssertEqual(PrivacyPresets.current(isOn: isOn)?.id, "yolo")
    }
}
