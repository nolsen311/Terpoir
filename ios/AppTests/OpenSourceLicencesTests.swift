// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

/// The generated licence list ships in the app, with the notices the
/// licences ask for, as on Android.
final class OpenSourceLicencesTests: XCTestCase {
    func testTheBundledListHasTheCoreAndItsData() {
        let notices = OpenSourceLicences.load()
        XCTAssertGreaterThan(notices.count, 50)
        XCTAssertTrue(notices.allSatisfy { !$0.texts.isEmpty && $0.texts.allSatisfy { !$0.isEmpty } })
        XCTAssertTrue(notices.contains { $0.section == "Rust core" && $0.name == "rusqlite" })
        XCTAssertTrue(notices.contains { $0.name == "sqlcipher-src" && $0.texts.contains { $0.contains("ZETETIC LLC") } })
        let mapLibre = notices.first { $0.name == "MapLibre Native" }
        XCTAssertTrue(mapLibre?.texts.first?.contains("Copyright (c) 2021 MapLibre contributors") ?? false)
        let kushy = notices.first { $0.name.hasPrefix("Kushy") }
        XCTAssertTrue(kushy?.texts.first?.contains("Copyright (c) 2016-present, Kushy.") ?? false)
    }

    func testListsParseAndGroupBySection() throws {
        let json = #"{"format":1,"components":[{"section":"Rust core","name":"b","version":"1","license":"MIT","texts":[0]},{"section":"Data","name":"a","version":"","license":"MIT","note":"n","texts":[0,1]}],"texts":["one","two"]}"#
        let notices = try XCTUnwrap(OpenSourceLicences.parse(Data(json.utf8)))
        XCTAssertEqual(notices.map(\.title), ["b 1", "a"])
        XCTAssertEqual(notices[1].texts, ["one", "two"])
        XCTAssertEqual(OpenSourceLicences.sections(notices).map(\.title), ["Rust core", "Data"])
        XCTAssertNil(OpenSourceLicences.parse(Data(#"{"format":2,"components":[],"texts":[]}"#.utf8)))
    }
}
