// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
import XCTest
@testable import Terpoir

@MainActor
final class FolderSyncTests: XCTestCase {
    private var files: JournalFiles!
    private var vault: MasterKeyVault!
    private var repo: JournalRepository!
    private var folder: URL!
    private var session: JournalSession!

    override func setUp() async throws {
        files = JournalFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent("terpoir-sync-\(UUID().uuidString)"))
        vault = MasterKeyVault(label: "app.terpoir.tests.\(UUID().uuidString)", wrappedFile: files.wrappedMasterKey, secureEnclave: false)
        session = JournalSession(files: files, vault: vault)
        _ = try session.create(protection: .unprotectedForTests)
        guard case let .unlocked(journal) = session.state else { return XCTFail("not unlocked") }
        repo = JournalRepository(journal: journal)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("terpoir-folder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        vault.delete()
        try? FileManager.default.removeItem(at: files.root)
        try? FileManager.default.removeItem(at: folder)
    }

    func testOnlyBlobNamesCount() {
        XCTAssertTrue(isBlobName(String(repeating: "a1", count: 16) + ".terpoir"))
        XCTAssertFalse(isBlobName("terpoir.key"))
        XCTAssertFalse(isBlobName(String(repeating: "a1", count: 16) + ".terpoir.partial"))
        XCTAssertFalse(isBlobName(String(repeating: "A1", count: 16) + ".terpoir"))
    }

    func testWritesAndProbesFollowAndroidsRules() {
        let own: Set<String> = ["a", "b"]
        XCTAssertFalse(mustWrite(fingerprint: "f", written: "f", own: own, present: own.union(["c"])))
        XCTAssertTrue(mustWrite(fingerprint: "g", written: "f", own: own, present: own))
        XCTAssertTrue(mustWrite(fingerprint: "f", written: "f", own: [], present: []))
        XCTAssertTrue(mustWrite(fingerprint: "f", written: "f", own: own, present: ["a"]))
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(mustProbe(writing: true, working: nil, lastProbe: nil, now: now))
        XCTAssertTrue(mustProbe(writing: false, working: nil, lastProbe: now, now: now))
        XCTAssertFalse(mustProbe(writing: false, working: true, lastProbe: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(mustProbe(writing: false, working: true, lastProbe: now.addingTimeInterval(-86_400), now: now))
    }

    func testASyncWritesOnceThenOnlyReads() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "folder-\(UUID().uuidString)"))
        let sync = FolderSync(defaults: defaults)
        try sync.choose(folder)
        try repo.saveBrand(id: nil, BrandData(name: "Hilltop Farms"))
        let first = try XCTUnwrap(try repo.syncThroughFolder(sync, masterWrappedByRecovery: session.masterWrappedByRecovery))
        XCTAssertGreaterThan(first.written, 0)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(names.contains("terpoir.key"))
        XCTAssertFalse(names.contains { $0.hasSuffix(".partial") || $0 == "terpoir-check.tmp" })
        // Nothing changed: nothing written.
        let second = try XCTUnwrap(try repo.syncThroughFolder(sync, masterWrappedByRecovery: session.masterWrappedByRecovery))
        XCTAssertEqual(second.written, 0)
        XCTAssertEqual(sync.working, true)
        // The off-action forgets the folder; its files stay.
        sync.forget()
        XCTAssertNil(sync.folderName)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
