// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

/// Insights, as on Android (docs/design-decisions.md, "Insights engine"):
/// plain averages of the user's own ratings, worked out by the core on the
/// phone each time and never stored. Opt-in (the Privacy Center's
/// "Insights"); patterns, never advice.
enum InsightsToggle {
    static let key = "privacy.insights"

    static let toggle = PrivacyToggle(
        id: "insights",
        title: "Insights",
        does: "Looks for patterns in your own ratings, such as which terpenes or methods you tend to rate higher, and shows the sessions behind each one. Plain averages, computed on this phone when you open Insights.",
        leaves: "Nothing leaves your phone. Insights are worked out from your encrypted journal each time and never stored. What you dismiss or hide is remembered in your encrypted journal, so it syncs to your other devices and comes back with an export.",
        who: "No one else. Insights describe your own sessions; they are never advice.",
        undo: "Turn it off here. Insights disappear, and what you dismissed or hid is forgotten on every device you sync with.",
        defaultOn: false,
        // The off-action needs the journal, so the Privacy Center runs it
        // (`JournalRepository.forgetInsightFeedback`).
        onAction: {},
        offAction: {}
    )
}

extension TimelineInsightData {
    /// Unique across categories (a method's slug, a product's or strain's ID).
    var key: String { "\(category):\(subject)" }
}

/// Stars from thousandths, as Android shows them: one decimal.
func stars(_ milli: Int64) -> String {
    String(format: "%.1f", Double(milli) / 1000)
}

/// What an insight compared, in words.
func insightSubject(_ insight: InsightData) -> String {
    let name = insight.custom || insight.category == "lineage" ? insight.subject : label(insight.subject)
    switch insight.category {
    case "terpene": return "Products with \(name) as the top terpene"
    case "method": return "Sessions using \(name.lowercased())"
    case "form": return "\(name) products"
    case "strain_type": return "\(name) strains"
    case "lineage": return "\(name) and strains bred from it"
    case "time": return "Sessions in the \(insight.subject)"
    default: return name
    }
}

/// A category's name in "Hide … insights".
func insightCategoryName(_ category: String) -> String {
    switch category {
    case "strain_type": return "strain type"
    case "lineage": return "strain family"
    case "time": return "time of day"
    default: return category
    }
}

/// Minutes as Android writes them: "45 min", "1 h 30 min".
func minutesText(_ minutes: UInt32) -> String {
    let h = minutes / 60, m = minutes % 60
    if h == 0 { return "\(m) min" }
    return m == 0 ? "\(h) h" : "\(h) h \(m) min"
}

struct InsightsView: View {
    @ObservedObject var repo: JournalRepository
    @State private var opened: [String]?

    var body: some View {
        let _ = repo.revision
        let insights = repo.insights()
        let shops = repo.shopInsights()
        let timelines = repo.timelineInsights()
        List {
            Section {
                Text("Plain averages of your own ratings. One shows only when at least 5 rated sessions on each side differ by a star or more. Patterns, not advice.")
                    .font(.footnote)
                Text("Terpoir is a self-tracking journal, not a medical device: it doesn't diagnose, treat, cure or prevent any condition. For medical advice, diagnosis or treatment, talk to a healthcare professional.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Your sessions suggest") {
                if insights.isEmpty {
                    Text("No insights yet. Keep rating sessions; they appear once there is enough to compare.")
                        .foregroundStyle(.secondary)
                }
                ForEach(insights, id: \.key) { insight in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(insightSubject(insight)) averaged \(stars(insight.withAvgMilli))★, vs \(stars(insight.withoutAvgMilli))★ for your other sessions.")
                        Text("Based on \(insight.withSessions.count) sessions vs \(insight.withoutCount).")
                            .font(.footnote).foregroundStyle(.secondary)
                        if insight.fromStrainProfiles > 0 {
                            Text("\(insight.fromStrainProfiles) of these have no terpenes on their labels, so their strain's dominant terpene is used instead.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if !insight.confounders.isEmpty {
                            Text("These sessions also differ in \(insight.confounders.map(insightCategoryName).joined(separator: " and ")), which could explain it.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("Sessions") { opened = insight.withSessions }
                            Spacer()
                            Menu("More") {
                                Button("Dismiss") { try? repo.setInsightFeedback(key: insight.key, .dismissed) }
                                Button("Seems wrong") { try? repo.setInsightFeedback(key: insight.key, .wrong) }
                                Button("Hide \(insightCategoryName(insight.category)) insights") {
                                    try? repo.setInsightFeedback(key: insight.category, .muted)
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            if !shops.isEmpty {
                Section {
                    ForEach(shops, id: \.spot) { shop in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(shop.name).font(.headline)
                            let numbers = [
                                shop.avgRatingMilli.map { "\(stars($0))★ average" },
                                shop.hitRatePercent.map { "\($0)% hits" },
                                "\(shop.sessions.count) sessions",
                            ].compactMap { $0 }
                            Text(numbers.joined(separator: " · ")).font(.footnote)
                            if let days = shop.avgAgeDays {
                                Text("Products from here were \(days) days old on average when bought.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Button("Sessions") { opened = shop.sessions }.buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("Shops")
                } footer: {
                    Text("Sessions grouped by the Re-up Spot each product came from. A shop shows once it has 5 rated sessions.")
                }
            }
            if !timelines.isEmpty {
                Section {
                    ForEach(timelines, id: \.key) { t in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.category == "method" ? label(t.name) : t.name).font(.headline)
                            Text(timelineLine(t)).font(.footnote)
                            ForEach(Array(t.comparisons.enumerated()), id: \.offset) { _, c in
                                Text(comparisonLine(c)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Button("Sessions") { opened = t.sessions }.buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("How it usually goes")
                } footer: {
                    Text("From the timeline points you set: the middle value over your sessions. Shows once 3 sessions have points.")
                }
            }
        }
        .navigationTitle("Insights")
        .sheet(isPresented: Binding(get: { opened != nil }, set: { if !$0 { opened = nil } })) {
            NavigationStack { InsightSessions(repo: repo, ids: opened ?? []) }
        }
    }

    private func timelineLine(_ t: TimelineInsightData) -> String {
        var parts: [String] = []
        if let onset = t.onsetMin { parts.append("comes on by \(minutesText(onset))") }
        let level = timelineLevelNames[min(Int(t.peakLevel), timelineLevelNames.count - 1)].lowercased()
        parts.append("peaks around \(minutesText(t.peakMin)) at \(level)")
        if let eases = t.easesMin { parts.append("eases off by \(minutesText(eases))") }
        let line = parts.joined(separator: ", ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    private func comparisonLine(_ c: TimelineComparisonData) -> String {
        let method = label(c.method).lowercased()
        let evidence = "\(c.sessions) vs \(c.othersCount) sessions"
        switch c.measure {
        case "onset":
            return "Comes on \(c.this < c.others ? "faster" : "slower") than your other \(method) sessions: about \(minutesText(c.this)) against \(minutesText(c.others)) (\(evidence))."
        case "peak_time":
            return "Peaks \(c.this < c.others ? "sooner" : "later") than your other \(method) sessions: about \(minutesText(c.this)) against \(minutesText(c.others)) (\(evidence))."
        case "peak_level":
            let this = timelineLevelNames[min(Int(c.this), 5)].lowercased(), others = timelineLevelNames[min(Int(c.others), 5)].lowercased()
            return "Peaks \(c.this > c.others ? "stronger" : "milder") than your other \(method) sessions: \(this) against \(others) (\(evidence))."
        default:
            return "Eases off \(c.this < c.others ? "sooner" : "later") than your other \(method) sessions: about \(minutesText(c.this)) against \(minutesText(c.others)) (\(evidence))."
        }
    }
}

/// The sessions behind an insight, newest first; each opens in the editor.
private struct InsightSessions: View {
    @ObservedObject var repo: JournalRepository
    let ids: [String]
    @State private var editing: EditTarget?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let names = CatalogNames(repo)
        let products = Dictionary(uniqueKeysWithValues: repo.products().map { ($0.id, $0.data) })
        let sessions = ids.compactMap { id in repo.session(id).map { Entry(id: id, data: $0) } }
            .sorted { $0.data.when.unixMs > $1.data.when.unixMs }
        List(sessions, id: \.id) { entry in
            Button { editing = EditTarget(id: entry.id) } label: {
                SessionRow(session: entry.data, products: products, names: names)
            }
            .foregroundStyle(.primary)
        }
        .navigationTitle("Sessions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .sheet(item: $editing) { target in
            NavigationStack { SessionEditor(repo: repo, id: target.id) }
        }
    }
}
