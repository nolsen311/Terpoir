// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore
import UIKit
import XCTest
@testable import Terpoir

/// The App Store screenshots, drawn from the real screens over a demo
/// journal on the real core, as Android's `StoreScreenshots`: never mocked
/// up, text and the app's own UI only (App Store guideline 2.3.8). Its own
/// target and scheme, run on demand by `ios/scripts/store-screenshots.sh`
/// on the App Store's largest iPhone; never part of the normal tests.
@MainActor
final class StoreScreenshots: XCTestCase {
    private var files: JournalFiles!
    private var vault: MasterKeyVault!
    private var out: URL!

    override func setUp() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["TERPOIR_SCREENSHOTS"], "Set TERPOIR_SCREENSHOTS to the output folder.")
        out = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        files = JournalFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent("terpoir-screens-\(UUID().uuidString)"))
        vault = MasterKeyVault(label: "app.terpoir.screenshots.\(UUID().uuidString)", wrappedFile: files.wrappedMasterKey, secureEnclave: false)
        // The screens as a settled user sees them: tours done, insights on.
        OnboardingFlags().homeTourSeen = true
        OnboardingFlags().productsTourSeen = true
        UserDefaults.standard.set(true, forKey: InsightsToggle.key)
    }

    override func tearDown() async throws {
        vault.delete()
        try? FileManager.default.removeItem(at: files.root)
    }

    func testDrawTheStoreScreenshots() async throws {
        let session = JournalSession(files: files, vault: vault)
        _ = try session.create(protection: .unprotectedForTests)
        guard case let .unlocked(journal) = session.state else { return XCTFail("expected the journal unlocked") }
        let repo = JournalRepository(journal: journal)
        try seedDemo(repo)

        try await save("1_journal", JournalHome(journal: journal, onLock: {}, masterWrappedByRecovery: { Data() }))
        // A five-star night with the gummies.
        let gummies = try XCTUnwrap(repo.sessions().first { $0.data.rating == 5 })
        try await save("2_session", NavigationStack { SessionEditor(repo: repo, id: gummies.id) })
        try await save("3_insights", NavigationStack { InsightsView(repo: repo) })
        try await save("4_products", NavigationStack { ProductsList(repo: repo, onLock: {}) })
        try await save("5_privacy", NavigationStack { PrivacyCenterView(repo: repo) })
    }

    /// Shows `view` full screen in its own window, lets it settle, and
    /// writes what's drawn at the screen's scale.
    private func save<V: View>(_ name: String, _ view: V) async throws {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(2))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: out.appendingPathComponent("\(name).png"))
    }
}
