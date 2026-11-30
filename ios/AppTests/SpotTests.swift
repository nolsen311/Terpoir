// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
import XCTest
@testable import Terpoir

@MainActor
final class SpotTests: XCTestCase {
    private var files: JournalFiles!
    private var vault: MasterKeyVault!
    private var repo: JournalRepository!

    override func setUp() async throws {
        files = JournalFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent("terpoir-spot-\(UUID().uuidString)"))
        vault = MasterKeyVault(label: "app.terpoir.tests.\(UUID().uuidString)", wrappedFile: files.wrappedMasterKey, secureEnclave: false)
        let session = JournalSession(files: files, vault: vault)
        _ = try session.create(protection: .unprotectedForTests)
        guard case let .unlocked(journal) = session.state else { return XCTFail("not unlocked") }
        repo = JournalRepository(journal: journal)
    }

    override func tearDown() async throws {
        vault.delete()
        try? FileManager.default.removeItem(at: files.root)
    }

    func testANewSpotGetsANeutralNameNotTakenYet() {
        XCTAssertEqual(nextSpotName([]), "Spot 1")
        XCTAssertEqual(nextSpotName(["Spot 1", "Spot 3", "Riverside"]), "Spot 2")
        XCTAssertEqual(nextSpotName(["Spotted owl"]), "Spot 1")
    }

    func testSpotsKeepTheirPurposesAndFieldsThisEditorDoesntShow() throws {
        let id = try repo.saveSpot(id: nil, SpotData(
            name: "Spot 1", purposes: [.builtin(slug: "chill")], latE7: 450_000_000, lonE7: -1_220_000_000,
            accuracyM: 50, radiusM: nil, purchasePrompts: false
        ))
        var spot = try XCTUnwrap(repo.spot(id))
        spot.name = "Riverside"
        spot.purposes.append(.builtin(slug: "re_up"))
        try repo.saveSpot(id: id, spot)
        let saved = try XCTUnwrap(repo.spot(id))
        XCTAssertEqual(saved.name, "Riverside")
        XCTAssertEqual(saved.purposes, [.builtin(slug: "chill"), .builtin(slug: "re_up")])
        XCTAssertEqual(saved.latE7, 450_000_000)
        XCTAssertEqual(repo.spots().map(\.id), [id])
    }
}
