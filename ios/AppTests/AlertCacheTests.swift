// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

final class AlertCacheTests: XCTestCase {
    func testAnAlertSaysOnlyWhatItsTierAllows() {
        let spot = CachedSpot(name: "Spot 3", sessions: 4, ratingTenths: 42, lastProduct: "Blue Dream")
        XCTAssertEqual(AlertTier.from(names: false, details: false), .discreet)
        XCTAssertEqual(AlertTier.from(names: true, details: false), .named)
        XCTAssertEqual(AlertTier.from(names: false, details: true), .rich)
        XCTAssertEqual(alertText(spot, tier: .discreet).title, "Did you hit a spot?")
        XCTAssertEqual(alertText(nil, tier: .rich).title, "Did you hit a spot?")
        XCTAssertEqual(alertText(spot, tier: .named).title, "You're at Spot 3")
        XCTAssertEqual(alertText(spot, tier: .named).body, "Tap to see where.")
        XCTAssertEqual(alertText(spot, tier: .rich).body, "4.2★ · 4 sessions · last: Blue Dream")
        XCTAssertFalse(SpotWatch.namesToggle.defaultOn)
        XCTAssertFalse(SpotWatch.detailsToggle.defaultOn)
    }

    func testLoweringTheTierNarrowsTheCacheAndOffDeletesIt() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "alerts-\(UUID().uuidString)/spots.json")
        let cache = AlertCache(url: url)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        cache.write(["s0": CachedSpot(name: "Spot 3", sessions: 4, ratingTenths: 42, lastProduct: "Blue Dream")])
        XCTAssertEqual(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        cache.narrow(to: .named)
        XCTAssertEqual(cache.read(), ["s0": CachedSpot(name: "Spot 3")])
        cache.narrow(to: .discreet)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        // Nothing to show writes no file at all.
        cache.write([:])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
