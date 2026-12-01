// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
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

    func testALinesPackageReadsAsBought() {
        XCTAssertEqual(sizeText(PackageSizeData(milli: 3_500, unit: "g", pack: nil, per: nil)), "3.5 g")
        XCTAssertEqual(sizeText(PackageSizeData(milli: 500, unit: "g", pack: 5, per: "each")), "5 × 0.5 g")
        XCTAssertEqual(sizeText(PackageSizeData(milli: 100, unit: "mg", pack: 10, per: "total")), "10-pack, 0.1 mg in all")
        XCTAssertEqual(sizeText(PackageSizeData(milli: nil, unit: nil, pack: 5, per: nil)), "5-pack")
        XCTAssertNil(lineSize(ItemBreakdownData(
            name: "GUMMIES", sizeMilli: nil, sizeUnit: nil, form: "edible", strainType: nil, quantity: nil, pack: nil, other: [], subtype: nil
        )))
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
