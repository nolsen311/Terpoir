// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore
import UIKit
import UniformTypeIdentifiers

/// One line of a share: what it is and what it says.
struct ShareLine: Equatable {
    let label: String
    let value: String
}

/// What the user chose to share: a title, the lines, and the small "made
/// with Terpoir" mark unless they dropped it.
struct ShareText: Equatable {
    let title: String
    let lines: [ShareLine]
    let mark: String?

    /// The plain-text version, as Android's.
    var plain: String {
        var text = ([title] + lines.map { "\($0.label): \($0.value)" }).joined(separator: "\n")
        if let mark { text += "\n\n" + mark }
        return text
    }
}

/// A field the user can add to or leave out of a share.
struct ShareOption: Identifiable, Equatable {
    let id: String
    let label: String
    let startsOn: Bool
}

/// How much of a session's time is shared; none by default.
enum ShareDate: String, CaseIterable, Identifiable {
    case none = "No date", date = "Date only", dateTime = "Date and time"
    var id: Self { self }
}

let shareMark = "Made with Terpoir"

/// Options that show a data point the user can hide ("What I track").
private let optionDataPoints: [String: DataPoint] = [
    "strain": .strain, "intention": .intention, "timeline": .timeline,
    "cannabinoids": .potency, "terpenes": .terpenes, "batch": .batch,
]

/// What a session share offers, as on Android: product, strain, rating and
/// effects start included; the timeline only when it has points, targeted
/// symptoms only while their section is on and the session has some.
func sessionShareOptions(_ session: SessionData, symptomsOn: Bool, tracking: Tracking) -> [ShareOption] {
    var options = [
        ShareOption(id: "product", label: "Product", startsOn: true),
        ShareOption(id: "strain", label: "Strain", startsOn: true),
        ShareOption(id: "ratings", label: "Rating", startsOn: true),
        ShareOption(id: "effects", label: "Effects", startsOn: true),
        ShareOption(id: "method", label: "How (method and dose)", startsOn: false),
        ShareOption(id: "intention", label: "Intention", startsOn: false),
        ShareOption(id: "timeline", label: "Timeline", startsOn: false),
        ShareOption(id: "spot", label: "Spot", startsOn: false),
        ShareOption(id: "notes", label: "Notes", startsOn: false),
    ]
    if session.timelineLevels.isEmpty { options.removeAll { $0.id == "timeline" } }
    if symptomsOn, !session.symptoms.isEmpty {
        options.append(ShareOption(id: "symptoms", label: "Targeted symptoms", startsOn: false))
    }
    return options.filter { optionDataPoints[$0.id].map(tracking.shows) ?? true }
}

/// What a product share offers; batch starts out.
func productShareOptions(tracking: Tracking) -> [ShareOption] {
    [
        ShareOption(id: "strain", label: "Strain", startsOn: true),
        ShareOption(id: "form", label: "Form", startsOn: true),
        ShareOption(id: "cannabinoids", label: "THC and CBD", startsOn: true),
        ShareOption(id: "terpenes", label: "Terpenes", startsOn: true),
        ShareOption(id: "batch", label: "Batch", startsOn: false),
    ].filter { optionDataPoints[$0.id].map(tracking.shows) ?? true }
}

/// Everything a session share draws on, read once from the journal.
struct SessionShareSource {
    let session: SessionData
    let products: [String]
    let strains: [String]
    let effectNames: [String: String]
    let spot: String?
    let notes: [String]
    let symptomNames: [String: String]
    let showDose: Bool
}

func sessionShare(_ source: SessionShareSource, chosen: Set<String>, date: ShareDate, mark: String?) -> ShareText {
    let s = source.session
    var lines: [ShareLine] = []
    switch date {
    case .none: break
    case .date: lines.append(ShareLine(label: "Date", value: shareDate(s.when, time: false)))
    case .dateTime: lines.append(ShareLine(label: "Date", value: shareDate(s.when, time: true)))
    }
    if chosen.contains("product"), !source.products.isEmpty {
        lines.append(ShareLine(label: "Product", value: source.products.joined(separator: ", ")))
    }
    if chosen.contains("strain"), !source.strains.isEmpty {
        lines.append(ShareLine(label: "Strain", value: source.strains.joined(separator: ", ")))
    }
    if chosen.contains("method"), !s.lines.isEmpty {
        let how = s.lines.map { line -> String in
            let dose = source.showDose
                ? line.doseMilli.map { "\(milliText($0)) \(line.doseUnit.map(label) ?? "")".trimmingCharacters(in: .whitespaces) }
                : nil
            return [label(line.method), dose].compactMap { $0 }.joined(separator: ", ")
        }
        lines.append(ShareLine(label: "How (method and dose)", value: how.joined(separator: "; ")))
    }
    if chosen.contains("intention"), let intention = s.intention {
        lines.append(ShareLine(label: "Intention", value: label(intention)))
    }
    if chosen.contains("ratings") {
        let parts = [
            s.rating.map { "\($0)/5" },
            s.wouldRepeat.map { $0 ? "would repeat" : "wouldn't repeat" },
        ].compactMap { $0 }
        if !parts.isEmpty { lines.append(ShareLine(label: "Rating", value: parts.joined(separator: ", "))) }
    }
    if chosen.contains("effects") {
        let effects = s.effects.filter { $0.value > 0 }.map { "\(tagLabel($0.tag, source.effectNames)) \($0.value)/5" }
        if !effects.isEmpty { lines.append(ShareLine(label: "Effects", value: effects.joined(separator: ", "))) }
    }
    if chosen.contains("timeline"), !s.timelineLevels.isEmpty {
        // The set points only; nothing guessed is shared.
        let points = s.timelineLevels.sorted { $0.minute < $1.minute }
            .map { "\(durationLabel($0.minute)) \(min($0.level, 5))/5" }
        lines.append(ShareLine(label: "Timeline", value: points.joined(separator: " · ")))
    }
    if chosen.contains("spot"), let spot = source.spot {
        lines.append(ShareLine(label: "Spot", value: spot))
    }
    if chosen.contains("symptoms"), !s.symptoms.isEmpty {
        let results = ["helped": "helped", "did_not_help": "didn't help", "not_rated": "not rated"]
        let symptoms = s.symptoms.map { "\(tagLabel($0.tag, source.symptomNames)): \(results[$0.result] ?? $0.result)" }
        lines.append(ShareLine(label: "Targeted symptoms", value: symptoms.joined(separator: ", ")))
    }
    if chosen.contains("notes"), !source.notes.isEmpty {
        lines.append(ShareLine(label: "Notes", value: source.notes.joined(separator: "\n")))
    }
    return ShareText(title: "A session", lines: lines, mark: mark)
}

func productShare(_ product: ProductData, title: String, strains: [String], terpeneNames: [String: String], chosen: Set<String>, mark: String?) -> ShareText {
    var lines: [ShareLine] = []
    if chosen.contains("strain"), !strains.isEmpty {
        lines.append(ShareLine(label: "Strain", value: strains.joined(separator: ", ")))
    }
    if chosen.contains("form"), let form = product.form {
        lines.append(ShareLine(label: "Form", value: label(form)))
    }
    if chosen.contains("cannabinoids") {
        let amounts = [
            product.thcMilli.map { "THC \(milliText($0)) \(product.thcUnit.map(label) ?? "")".trimmingCharacters(in: .whitespaces) },
            product.cbdMilli.map { "CBD \(milliText($0)) \(product.cbdUnit.map(label) ?? "")".trimmingCharacters(in: .whitespaces) },
        ].compactMap { $0 }
        if !amounts.isEmpty { lines.append(ShareLine(label: "THC and CBD", value: amounts.joined(separator: ", "))) }
    }
    if chosen.contains("terpenes"), !product.terpenes.isEmpty {
        let terpenes = product.terpenes.map { "\(tagLabel($0.tag, terpeneNames)) \(milliText($0.value))%" }
        lines.append(ShareLine(label: "Terpenes", value: terpenes.joined(separator: ", ")))
    }
    if chosen.contains("batch"), let batch = product.batch {
        lines.append(ShareLine(label: "Batch", value: batch))
    }
    return ShareText(title: title, lines: lines, mark: mark)
}

/// The session's day (and time), in the time zone it was logged in.
func shareDate(_ when: LocalTimeData, time: Bool) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = time ? .short : .none
    formatter.timeZone = TimeZone(secondsFromGMT: Int(when.utcOffsetMin) * 60)
    return formatter.string(from: Date(timeIntervalSince1970: Double(when.unixMs) / 1000))
}

/// The card's look: the brand palette, fixed so shares look the same
/// everywhere, as on Android.
private struct ShareCard: View {
    let share: ShareText

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(share.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color(red: 0.18, green: 0.37, blue: 0.24))
            ForEach(Array(share.lines.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.label).font(.system(size: 12)).foregroundStyle(Color(red: 0.30, green: 0.35, blue: 0.31))
                    Text(line.value).font(.system(size: 15)).foregroundStyle(Color(red: 0.12, green: 0.16, blue: 0.13))
                }
            }
            if let mark = share.mark {
                Text(mark).font(.system(size: 11)).foregroundStyle(Color(red: 0.30, green: 0.35, blue: 0.31))
            }
        }
        .padding(24)
        .frame(width: 312, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
        .padding(24)
        .background(Color(red: 0.95, green: 0.94, blue: 0.91))
        .environment(\.colorScheme, .light)
    }
}

/// The share screen, as Android's: pick the fields (private ones start
/// off), card or text with a live preview of exactly what goes out, the
/// mark's toggle, and the notice. The card is drawn in memory and handed to
/// the share sheet; it's never saved to Photos or the app's storage.
struct ShareEntryView: View {
    let options: [ShareOption]
    var dateChoice: Bool = false
    let build: (_ chosen: Set<String>, _ date: ShareDate, _ mark: String?) -> ShareText
    @Environment(\.dismiss) private var dismiss

    @State private var chosen: Set<String> = []
    @State private var started = false
    @State private var date = ShareDate.none
    @State private var asCard = true
    @State private var withMark = true
    @State private var copied = false

    var body: some View {
        let share = build(chosen, date, withMark ? shareMark : nil)
        Form {
            Section {
                ForEach(options) { option in
                    Toggle(option.label, isOn: Binding(
                        get: { chosen.contains(option.id) },
                        set: { on in if on { chosen.insert(option.id) } else { chosen.remove(option.id) } }
                    ))
                }
                if dateChoice {
                    Picker("Date", selection: $date) {
                        ForEach(ShareDate.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            } header: {
                Text("Choose what to share. Private details start switched off.")
            }
            Section("Preview") {
                Picker("Share as", selection: $asCard) {
                    Text("Card").tag(true)
                    Text("Text").tag(false)
                }
                .pickerStyle(.segmented)
                if asCard {
                    ShareCard(share: share).frame(maxWidth: .infinity)
                } else {
                    Text(share.plain).font(.callout).textSelection(.enabled)
                }
            }
            Section {
                // On by default; dropping it is one tap, with no nag.
                Toggle("C'mon, be cool, bud!", isOn: $withMark)
                if !withMark { Text("No worries, we get it ✌️").font(.footnote) }
            }
            Section {
                Text("Once shared, this is outside Terpoir's protection.").font(.footnote).foregroundStyle(.red)
                if asCard, let image = render(share) {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview(share.title, image: Image(uiImage: image))) {
                        Label("Share…", systemImage: "square.and.arrow.up")
                    }
                } else {
                    ShareLink(item: share.plain) { Label("Share…", systemImage: "square.and.arrow.up") }
                }
                Button("Copy text") {
                    copyExpiring(share.plain)
                    copied = true
                }
                Text(copied ? "Copied. It stays on this iPhone and is cleared after a minute." : "Copied text stays on this iPhone and is cleared after a minute.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Share")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .onAppear {
            guard !started else { return }
            started = true
            chosen = Set(options.filter(\.startsOn).map(\.id))
        }
    }

    @MainActor
    private func render(_ share: ShareText) -> UIImage? {
        let renderer = ImageRenderer(content: ShareCard(share: share))
        renderer.scale = 3
        return renderer.uiImage
    }
}

/// Copies `text` for this device only (never Universal Clipboard), cleared
/// after a minute: iOS's nearest to Android's sensitive clipboard.
func copyExpiring(_ text: String) {
    UIPasteboard.general.setItems(
        [[UTType.utf8PlainText.identifier: text]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
    )
}
