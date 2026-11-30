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

    func testFixesAreInTheCoresUnits() {
        let fix = CurrentLocation.fix(.init(latitude: 45.523064, longitude: -122.676483), accuracy: 64.2)
        XCTAssertEqual(fix, CurrentLocation.Fix(latE7: 455_230_640, lonE7: -1_226_764_830, accuracyM: 65))
    }

    func testANearbySpotIsFoundInTheCoreAndFarOnesAreNot() throws {
        let id = try repo.saveSpot(id: nil, SpotData(
            name: "Riverside", purposes: [.builtin(slug: "chill")], latE7: 455_230_640, lonE7: -1_226_764_830,
            accuracyM: 50, radiusM: nil, purchasePrompts: false
        ))
        let here = CurrentLocation.Fix(latE7: 455_231_000, lonE7: -1_226_765_000, accuracyM: 30)
        XCTAssertEqual(repo.spotsNear(here).first?.id, id)
        let far = CurrentLocation.Fix(latE7: 455_400_000, lonE7: -1_226_765_000, accuracyM: 30)
        XCTAssertTrue(repo.spotsNear(far).isEmpty)
    }

    func testShowNearbyIsOffAndKeptWhereTheJournalReadsIt() {
        XCTAssertFalse(ShowNearby.toggle.defaultOn)
        XCTAssertEqual("privacy." + ShowNearby.toggle.id, ShowNearby.key)
    }
}
