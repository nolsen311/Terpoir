// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import UIKit
import XCTest
@testable import Terpoir

final class HomeTourTests: XCTestCase {
    func testTheStepsRingEachControlAndEndWithTheSample() {
        XCTAssertEqual(tourSteps.dropLast().map(\.target), [.newEntry, .tab(1), .tab(2)])
        XCTAssertNil(tourSteps.last?.target)
    }

    @MainActor
    func testRingsFindTheirControlsWhereverTheyAre() {
        // A tab bar narrower than the screen and off to one side, as on iPad.
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 744, height: 1133))
        let bar = UIView(frame: CGRect(x: 200, y: 1050, width: 344, height: 60))
        window.addSubview(bar)
        for (i, title) in homeTabTitles.enumerated() {
            let button = UIView(frame: CGRect(x: CGFloat(i) * 114, y: 4, width: 114, height: 52))
            button.accessibilityLabel = title
            bar.addSubview(button)
        }
        let products = tourFrame(.tab(1), in: window)
        XCTAssertEqual(products, CGRect(x: 314, y: 1054, width: 114, height: 52))
        // Nothing found: no ring rather than a wrong one.
        XCTAssertNil(tourFrame(.newEntry, in: window))
        // A hidden copy (another tab's) doesn't count.
        let hidden = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        hidden.accessibilityLabel = "New entry"
        hidden.isHidden = true
        window.addSubview(hidden)
        XCTAssertNil(tourFrame(.newEntry, in: window))
        XCTAssertEqual(tourLabel(.tab(2)), "Your data")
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
