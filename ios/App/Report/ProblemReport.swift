// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import MetricKit
import SwiftUI
import UIKit

/// Problem reports by email (docs/design-decisions.md, "Problem reports"),
/// as on Android: the report opens in the user's own email app, addressed
/// and filled in; nothing is sent unless they send it, and they can read
/// and edit it first. Terpoir itself sends nothing.
///
/// A report holds only the app's version and build, the iOS version, which
/// problem it was (a fixed name), and the error's type (its type name, and
/// an NSError's domain and code, never its message). Never journal content,
/// keys, locations, file names, the device model or any identifier.
enum ProblemReport {
    /// Where reports go: the contact address in the privacy policy.
    static let address = "terpoirapp@gmail.com"

    static let describe = "What were you doing when this happened? (optional)"
    static let footer = "This report holds nothing from your journal. You can edit or delete anything in it before sending. If it shows a bug, what you wrote and the details above may be posted as a public issue on GitHub, without your name or email address."

    /// The report's text. `details` is extra non-identifying text, such as
    /// a crash's summary.
    static func body(problem: String, errorType: String? = nil, details: String? = nil) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = "\(info["CFBundleShortVersionString"] as? String ?? "unknown") (\(info["CFBundleVersion"] as? String ?? "?"))"
        var lines = [describe, "", "", "----", "Terpoir \(version), iOS app", "iOS \(UIDevice.current.systemVersion)", "Problem: \(problem)"]
        if let errorType { lines.append("Error: \(errorType)") }
        if let details { lines += ["", details] }
        lines += ["----", footer]
        return lines.joined(separator: "\n")
    }

    /// The error's type, and an NSError's domain and code; never its message.
    static func errorType(_ error: Error) -> String {
        let type = String(reflecting: Swift.type(of: error))
        let ns = error as NSError
        // Swift errors bridge with their type's name as the domain.
        return ns.domain == type || ns.domain.hasSuffix(".\(type)") ? "\(type) \(ns.code)" : "\(type) (\(ns.domain) \(ns.code))"
    }

    /// The `mailto:` link that opens the report, addressed and filled in.
    static func link(problem: String, body: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        parts.queryItems = [URLQueryItem(name: "subject", value: "Terpoir problem: \(problem)"), URLQueryItem(name: "body", value: body)]
        return parts.url
    }
}

/// A problem a report can be offered for.
struct Reportable: Equatable {
    let problem: String
    var errorType: String?
    var details: String?

    init(_ problem: String, error: Error? = nil, details: String? = nil) {
        self.problem = problem
        errorType = error.map(ProblemReport.errorType)
        self.details = details
    }
}

/// "Send a report" under an error message: opens the email app with a
/// report. Shows the address to write to if no email app opens.
struct ReportButton: View {
    let report: Reportable
    @Environment(\.openURL) private var openURL
    @State private var noEmailApp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button("Send a report") {
                let text = ProblemReport.body(problem: report.problem, errorType: report.errorType, details: report.details)
                guard let url = ProblemReport.link(problem: report.problem, body: text) else { return }
                openURL(url) { opened in noEmailApp = !opened }
            }
            .font(.footnote)
            if noEmailApp {
                Text("No email app opened. You can write to \(ProblemReport.address).")
                    .font(.footnote)
                    .textSelection(.enabled)
            }
        }
    }
}

/// Crash reports, as Android's crash summary: iOS hands the app its own
/// crash diagnostics (MetricKit) on a later launch, on the phone. Terpoir
/// keeps a short summary (the exception type and signal, and the crashed
/// thread's frames as binary and offset, at most 40; never a message or
/// the device model) in app-private storage outside backups, and the next
/// launch offers "Send report" or "Dismiss"; either deletes it. MetricKit
/// itself sends nothing; Apple's own collection follows the user's
/// analytics setting, as for every app.
@MainActor
final class CrashReports: NSObject, ObservableObject, MXMetricManagerSubscriber {
    static let shared = CrashReports()

    /// The summary of a crash to offer a report for, if any.
    @Published var pending: String?

    private let url = URL.applicationSupportDirectory.appending(path: "reports/crash.txt")

    override init() {
        super.init()
        pending = try? String(contentsOf: url, encoding: .utf8)
    }

    /// Starts receiving diagnostics; called at launch.
    func start() {
        MXMetricManager.shared.add(self)
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let crashes = payloads.flatMap { $0.crashDiagnostics ?? [] }
        guard let crash = crashes.last else { return }
        let summary = Self.summary(
            exceptionType: crash.exceptionType?.intValue, exceptionCode: crash.exceptionCode?.intValue,
            signal: crash.signal?.intValue, stack: crash.callStackTree.jsonRepresentation()
        )
        Task { @MainActor in self.keep(summary) }
    }

    private func keep(_ summary: String) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(summary.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var file = url
            try file.setResourceValues(values)
            pending = summary
        } catch {}
    }

    /// Sent or dismissed: the summary is deleted.
    func clear() {
        try? FileManager.default.removeItem(at: url)
        pending = nil
    }

    /// The crash's types and the crashed thread's frames (binary and
    /// offset), from MetricKit's call stack tree; nothing else.
    nonisolated static func summary(exceptionType: Int?, exceptionCode: Int?, signal: Int?, stack: Data) -> String {
        var lines = ["Crash: exception type \(exceptionType.map(String.init) ?? "?"), code \(exceptionCode.map(String.init) ?? "?"), signal \(signal.map(String.init) ?? "?")"]
        if let tree = try? JSONSerialization.jsonObject(with: stack) as? [String: Any],
           let stacks = tree["callStacks"] as? [[String: Any]],
           let crashed = stacks.first(where: { $0["threadAttributed"] as? Bool == true }) ?? stacks.first {
            var frames: [String] = []
            var next = crashed["callStackRootFrames"] as? [[String: Any]] ?? []
            while let frame = next.first, frames.count < 40 {
                let binary = frame["binaryName"] as? String ?? "?"
                let offset = frame["offsetIntoBinaryTextSegment"] as? Int ?? 0
                frames.append("\(binary) +\(offset)")
                next = frame["subFrames"] as? [[String: Any]] ?? []
            }
            lines += frames
        }
        return lines.joined(separator: "\n")
    }
}

/// The next launch's offer, as on Android: "Send report" or "Dismiss".
struct CrashReportPrompt: ViewModifier {
    @ObservedObject var crashes = CrashReports.shared
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert("Terpoir closed unexpectedly", isPresented: Binding(
            get: { crashes.pending != nil }, set: { if !$0 { crashes.pending = nil } }
        )) {
            Button("Send report") {
                if let summary = crashes.pending,
                   let url = ProblemReport.link(problem: "crash", body: ProblemReport.body(problem: "crash", details: summary)) {
                    openURL(url)
                }
                crashes.clear()
            }
            Button("Dismiss", role: .cancel) { crashes.clear() }
        } message: {
            Text("A report by email can help fix it. It holds nothing from your journal, and you can read it before sending.")
        }
    }
}
