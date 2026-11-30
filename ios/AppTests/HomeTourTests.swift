// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

final class HomeTourTests: XCTestCase {
    func testTheStepsRingEachControlAndEndWithTheSample() {
        XCTAssertEqual(tourSteps.dropLast().map(\.target), [.newEntry, .tab(1), .tab(2)])
        XCTAssertNil(tourSteps.last?.target)
    }

    func testRingsSitOverTheirControls() {
        let size = CGSize(width: 390, height: 844)
        let products = tourRect(.tab(1), size: size, top: 47, bottom: 34)
        XCTAssertEqual(products.minX, 130, accuracy: 0.5)
        XCTAssertEqual(products.width, 130, accuracy: 0.5)
        XCTAssertEqual(products.maxY, 844 - 34, accuracy: 0.5)
        let plus = tourRect(.newEntry, size: size, top: 47, bottom: 34)
        XCTAssertEqual(plus.maxX, 390 - 16, accuracy: 0.5)
        XCTAssertEqual(plus.minY, 47, accuracy: 0.5)
    }

    func testTheSampleAsksForAProductAndARatingOnly() {
        XCTAssertFalse(sampleCanContinue(.product, product: nil, rating: 0))
        XCTAssertTrue(sampleCanContinue(.product, product: 0, rating: 0))
        XCTAssertTrue(sampleCanContinue(.effects, product: 0, rating: 0))
        XCTAssertFalse(sampleCanContinue(.rating, product: 0, rating: 0))
        XCTAssertTrue(sampleCanContinue(.rating, product: 0, rating: 4))
        XCTAssertEqual(sampleProducts.map(\.method).filter { vocabularyLabels[$0] == nil }, [])
    }

    func testTheTourShowsOnceUntilReplayed() throws {
        let name = "app.terpoir.tests.tour.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let flags = OnboardingFlags(defaults: defaults)
        XCTAssertFalse(flags.homeTourSeen)
        flags.homeTourSeen = true
        XCTAssertTrue(OnboardingFlags(defaults: defaults).homeTourSeen)
    }
}
