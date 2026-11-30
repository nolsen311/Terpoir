// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

@MainActor
final class CheckInTests: XCTestCase {
    func testTheDelayFollowsTheMethodAsOnAndroid() {
        XCTAssertEqual(CheckIns.defaultMinutes(["edible"]), 90)
        XCTAssertEqual(CheckIns.defaultMinutes(["tincture"]), 45)
        XCTAssertNil(CheckIns.defaultMinutes(["vaped_flower"]))
    }

    func testAReminderThatWouldBeInThePastIsSkipped() {
        let now = Date(timeIntervalSince1970: 10_000)
        let session: Int64 = 9_000_000 // 1,000 s before now
        XCTAssertEqual(CheckIns.fireDate(sessionMs: session, minutes: 90, now: now), Date(timeIntervalSince1970: 9_000 + 5_400))
        XCTAssertNil(CheckIns.fireDate(sessionMs: session, minutes: 10, now: now))
    }

    func testTappingOpensTheStoredSessionOnceAndForgetsIt() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "checkin-\(UUID().uuidString)"))
        let checkIns = CheckIns(defaults: defaults, center: nil)
        defaults.set("s1", forKey: CheckIns.sessionKey)
        checkIns.tapped()
        XCTAssertEqual(checkIns.opened, "s1")
        XCTAssertNil(defaults.string(forKey: CheckIns.sessionKey))
        defaults.set("s2", forKey: CheckIns.sessionKey)
        checkIns.cancelAll()
        XCTAssertNil(defaults.string(forKey: CheckIns.sessionKey))
    }

    func testTheToggleIsOffAndKeptWhereTheEditorReadsIt() {
        XCTAssertFalse(CheckIns.toggle.defaultOn)
        XCTAssertEqual("privacy." + CheckIns.toggle.id, CheckIns.key)
    }
}
