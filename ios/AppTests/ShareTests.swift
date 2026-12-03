// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
import XCTest
@testable import Terpoir

final class ShareTests: XCTestCase {
    func testTheTextIsTheTitleTheLinesAndTheMarkUnlessDropped() {
        let lines = [ShareLine(label: "Strain", value: "Blue Dream")]
        XCTAssertEqual(ShareText(title: "A session", lines: lines, mark: shareMark).plain, "A session\nStrain: Blue Dream\n\nMade with Terpoir")
        XCTAssertEqual(ShareText(title: "A session", lines: lines, mark: nil).plain, "A session\nStrain: Blue Dream")
    }

    func testAProductShareHoldsOnlyWhatWasChosen() {
        let product = ProductData(
            name: "Cart", form: "vape_cart", brand: nil, strains: [], thcMilli: 82_500, thcUnit: "percent", cbdMilli: nil,
            cbdUnit: nil, terpenes: [], batch: "A12", packageDateDay: nil, identifiers: [], shops: []
        )
        let chosen = productShare(product, title: "Cart", strains: ["Blue Dream"], terpeneNames: [:], chosen: ["strain", "cannabinoids"], mark: nil)
        XCTAssertEqual(chosen.lines.map(\.label), ["Strain", "THC and CBD"])
        XCTAssertEqual(chosen.lines.last?.value, "THC 82.5 %")
        // Batch starts out; nothing private is on by default.
        let everything = productShare(product, title: "Cart", strains: [], terpeneNames: [:], chosen: ["batch", "form"], mark: nil)
        XCTAssertEqual(everything.lines.map(\.value), [label("vape_cart"), "A12"])
    }
}
