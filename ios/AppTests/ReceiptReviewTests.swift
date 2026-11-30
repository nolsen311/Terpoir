// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

final class ReceiptReviewTests: XCTestCase {
    func testOnlyAShopTheUserNamedKeepsTheReceiptsNumbers() {
        XCTAssertEqual(ReviewShop.recognised("a").spot, "a")
        XCTAssertEqual(ReviewShop.guessed("b").spot, "b")
        XCTAssertNil(ReviewShop.new("Green Leaf").spot)
        XCTAssertNil(ReviewShop.none.spot)
        // A recognised shop or a guess saved without Yes teaches nothing.
        XCTAssertFalse(ReviewShop.recognised("a").confirmedByUser)
        XCTAssertFalse(ReviewShop.guessed("b").confirmedByUser)
        XCTAssertTrue(ReviewShop.confirmed("b").confirmedByUser)
        XCTAssertTrue(ReviewShop.new("Green Leaf").confirmedByUser)
    }

    func testTheProductsTourRingsThePlusAndShowsOnceUntilReplayed() throws {
        XCTAssertEqual(productsTourSteps.map(\.target), [nil, .control("New product"), nil])
        XCTAssertEqual(tourLabel(.control("New product")), "New product")
        let name = "app.terpoir.tests.productstour.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let flags = OnboardingFlags(defaults: defaults)
        XCTAssertFalse(flags.productsTourSeen)
        flags.productsTourSeen = true
        XCTAssertTrue(OnboardingFlags(defaults: defaults).productsTourSeen)
    }
}
