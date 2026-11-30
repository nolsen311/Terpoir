// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
import XCTest
@testable import Terpoir

@MainActor
final class InsightsTests: XCTestCase {
    private func insight(_ category: String, _ subject: String, custom: Bool = false) -> InsightData {
        InsightData(
            key: "\(category):\(subject)", category: category, subject: subject, custom: custom,
            withAvgMilli: 4_200, withoutAvgMilli: 3_000, withSessions: ["a", "b"], withoutCount: 5,
            confounders: [], fromStrainProfiles: 0
        )
    }

    func testInsightsAreWordedAsOnAndroid() {
        XCTAssertEqual(insightSubject(insight("time", "evening")), "Sessions in the evening")
        XCTAssertEqual(insightSubject(insight("lineage", "Haze")), "Haze and strains bred from it")
        XCTAssertEqual(insightSubject(insight("terpene", "Pinene Plus", custom: true)), "Products with Pinene Plus as the top terpene")
        XCTAssertEqual(stars(4_250), "4.2")
        XCTAssertEqual(insightCategoryName("strain_type"), "strain type")
        XCTAssertEqual(minutesText(45), "45 min")
        XCTAssertEqual(minutesText(90), "1 h 30 min")
        XCTAssertEqual(minutesText(120), "2 h")
    }

    func testTheInsightsToggleIsOffAndKeptWhereTheJournalReadsIt() {
        XCTAssertFalse(InsightsToggle.toggle.defaultOn)
        XCTAssertEqual("privacy." + InsightsToggle.toggle.id, InsightsToggle.key)
    }
}
