// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import TerpoirCore
import XCTest
@testable import Terpoir

@MainActor
final class SpotWatchTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "app.terpoir.tests.spotwatch.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func alert(_ lat: Int32, sessions: UInt32 = 1) -> SpotAlert {
        SpotAlert(latE7: lat, lonE7: 0, radiusM: 50, name: "Somewhere", sessions: sessions, averageRatingTenths: nil, lastProduct: nil)
    }

    func testRegionsAreOpaqueNearestFirstAndAtMostTwenty() {
        let alerts = (0..<30).map { alert(Int32($0) * 1_000_000) }
        let prompts = [PromptFence(latE7: 290_000_000, lonE7: 0, radiusM: 120)]
        // Without a fix: reminders first, then the core's order.
        let unsorted = SpotWatch.choose(alerts: alerts, prompts: prompts, near: nil)
        XCTAssertEqual(unsorted.count, SpotWatch.regionLimit)
        XCTAssertEqual(unsorted.first?.id, "p0")
        XCTAssertEqual(unsorted[1].id, "s0")
        // With one: nearest first, so the far reminder drops out.
        let near = SpotWatch.choose(alerts: alerts, prompts: prompts, near: CurrentLocation.Fix(latE7: 0, lonE7: 0, accuracyM: 100))
        XCTAssertEqual(near.first?.id, "s0")
        XCTAssertFalse(near.contains { $0.id == "p0" })
        // IDs never carry a name or record ID.
        XCTAssertTrue(near.allSatisfy { $0.id.range(of: #"^[sp]\d+$"#, options: .regularExpression) != nil })
    }

    func testAnAlertNeedsAStopAndThenWaitsFourHours() {
        let watch = SpotWatch(defaults: defaults, center: nil)
        defaults.set(true, forKey: SpotWatch.notifyKey)
        let start = Date(timeIntervalSince1970: 1_000_000)
        // Driving past: in and out within the dwell takes back the quiet period.
        watch.entered("s0", at: start)
        watch.left("s0", at: start.addingTimeInterval(60))
        XCTAssertEqual(defaults.double(forKey: "spotwatch.quiet_until"), 0)
        // A real stop: the alert stands, and the next spot within 4 hours is quiet.
        watch.entered("s1", at: start)
        watch.left("s1", at: start.addingTimeInterval(SpotWatch.dwell + 60))
        let quiet = defaults.double(forKey: "spotwatch.quiet_until")
        XCTAssertEqual(quiet, start.addingTimeInterval(SpotWatch.dwell + SpotWatch.quietPeriod).timeIntervalSince1970)
        watch.entered("s2", at: start.addingTimeInterval(3_600))
        XCTAssertEqual(defaults.double(forKey: "spotwatch.quiet_until"), quiet)
        // Off clears the quiet period.
        watch.notifyOff()
        XCTAssertEqual(defaults.double(forKey: "spotwatch.quiet_until"), 0)
    }

    func testAPurchaseReminderNeedsAStopAndComesOnceADay() {
        let watch = SpotWatch(defaults: defaults, center: nil)
        defaults.set(true, forKey: SpotWatch.promptsKey)
        let start = Date(timeIntervalSince1970: 2_000_000)
        watch.entered("p0", at: start)
        watch.left("p0", at: start.addingTimeInterval(60))
        XCTAssertNil(defaults.stringArray(forKey: "spotwatch.prompted"))
        watch.entered("p0", at: start.addingTimeInterval(120))
        XCTAssertNotEqual(defaults.double(forKey: "spotwatch.entered.p0"), 0)
        watch.left("p0", at: start.addingTimeInterval(120 + SpotWatch.dwell))
        XCTAssertEqual(defaults.stringArray(forKey: "spotwatch.prompted"), ["p0"])
        // Only while inside is the arrival kept.
        XCTAssertEqual(defaults.double(forKey: "spotwatch.entered.p0"), 0)
        // Off forgets everything.
        watch.entered("p1", at: start.addingTimeInterval(600))
        watch.promptsOff()
        XCTAssertEqual(defaults.double(forKey: "spotwatch.entered.p1"), 0)
        XCTAssertNil(defaults.stringArray(forKey: "spotwatch.prompted"))
        XCTAssertFalse(SpotWatch.notifyToggle.defaultOn)
        XCTAssertFalse(SpotWatch.promptsToggle.defaultOn)
    }
}
