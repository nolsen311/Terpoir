// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

final class ProblemReportTests: XCTestCase {
    private struct Broken: Error {}

    func testAReportNamesTheProblemAndTheErrorsTypeNeverItsMessage() {
        let secret = NSError(domain: NSCocoaErrorDomain, code: 4, userInfo: [NSLocalizedDescriptionKey: "journal-2026.terpoir is missing"])
        let report = Reportable("export_save_failed", error: secret)
        let body = ProblemReport.body(problem: report.problem, errorType: report.errorType)
        XCTAssertTrue(body.contains("Problem: export_save_failed"))
        XCTAssertTrue(body.contains("NSCocoaErrorDomain 4"))
        XCTAssertFalse(body.contains("journal-2026"))
        XCTAssertTrue(body.contains("iOS "))
        XCTAssertTrue(ProblemReport.errorType(Broken()).contains("Broken"))
    }

    func testTheReportOpensAddressedAndFilledIn() throws {
        let url = try XCTUnwrap(ProblemReport.link(problem: "unlock_failed", body: "a & b"))
        XCTAssertEqual(url.scheme, "mailto")
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.path, "terpoirapp@gmail.com")
        XCTAssertEqual(parts.queryItems?.first { $0.name == "subject" }?.value, "Terpoir problem: unlock_failed")
        XCTAssertEqual(parts.queryItems?.first { $0.name == "body" }?.value, "a & b")
    }

    func testACrashSummaryHoldsTypesAndTheCrashedThreadsFramesOnly() throws {
        let tree: [String: Any] = ["callStacks": [
            ["threadAttributed": false, "callStackRootFrames": [["binaryName": "Other", "offsetIntoBinaryTextSegment": 1]]],
            ["threadAttributed": true, "callStackRootFrames": [[
                "binaryName": "Terpoir", "offsetIntoBinaryTextSegment": 1234,
                "subFrames": [["binaryName": "libswiftCore.dylib", "offsetIntoBinaryTextSegment": 99]],
            ]]],
        ]]
        let summary = CrashReports.summary(
            exceptionType: 1, exceptionCode: 0, signal: 11, stack: try JSONSerialization.data(withJSONObject: tree)
        )
        XCTAssertEqual(summary, "Crash: exception type 1, code 0, signal 11\nTerpoir +1234\nlibswiftCore.dylib +99")
    }
}
