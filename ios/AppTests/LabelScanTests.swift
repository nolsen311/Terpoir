// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
import Vision
import XCTest
@testable import Terpoir

final class LabelScanTests: XCTestCase {
    func testVisionBoxesBecomeTheCoresPixelsFromTheTop() {
        // Vision: normalised, origin at the bottom left.
        let piece = PhotoReader.piece("THC 22.5%", box: CGRect(x: 0.1, y: 0.7, width: 0.5, height: 0.1), width: 1000, height: 2000)
        XCTAssertEqual(piece.left, 100)
        XCTAssertEqual(piece.right, 600)
        XCTAssertEqual(piece.top, 400)
        XCTAssertEqual(piece.bottom, 600)
    }

    func testRowsAreReadTopToBottomWithTheirCodes() {
        let pieces = [
            PhotoReader.piece("Batch A12", box: CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.05), width: 1000, height: 1000),
            PhotoReader.piece("Blue Dream", box: CGRect(x: 0.1, y: 0.8, width: 0.4, height: 0.05), width: 1000, height: 1000),
        ]
        let read = PhotoRead(rows: groupTextRows(pieces: pieces), codes: [])
        XCTAssertEqual(read.text, "Blue Dream\nBatch A12")
        XCTAssertTrue(PhotoReader.twoDimensional.contains(.qr))
        XCTAssertFalse(PhotoReader.twoDimensional.contains(.ean13))
    }

    func testAmountsReadAndShowAsTheyWereTyped() {
        XCTAssertEqual(MilliInput("22.5"), .value(22_500))
        XCTAssertEqual(MilliInput("3,5"), .value(3_500))
        XCTAssertEqual(MilliInput(" "), .empty)
        XCTAssertEqual(MilliInput("lots"), .invalid)
        XCTAssertEqual(MilliInput("-1"), .invalid)
        XCTAssertEqual(milliText(22_500), "22.5")
        XCTAssertEqual(milliText(20_000), "20")
        XCTAssertEqual(potencyUnits, ["percent", "mg_per_unit", "mg_total"])
    }
}
