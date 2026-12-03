// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

/// A session: when, what was had (one product, method and dose), going in
/// (intention, solo or with others, mood before), effects, the timeline,
/// targeted symptoms (while the Privacy Center shows them), mood after, a
/// rating and whether you'd have it again, and its notes, with what they
/// name suggested back ("From what you said", docs/design-decisions.md,
/// "One add button"). Fields it doesn't show yet
/// (spot, attachments...) and fields hidden in "What I track" are
/// kept as they are.
struct SessionEditor: View {
    @ObservedObject var repo: JournalRepository
    let id: String?
    /// A new entry logged from "You're near": its spot, pre-attached.
    var spotForNew: String?
    @Environment(\.dismiss) private var dismiss

    @State private var loaded: SessionData?
    @State private var sharing = false
    @State private var when = Date()
    @State private var product = ""
    @State private var method = ""
    @State private var dose = ""
    @State private var doseUnit = ""
    @State private var effects: Set<String> = []
    @State private var rating = 0
    @State private var wouldRepeat: Bool?
    /// Where it happened: a saved spot's ID, or "" for none.
    @State private var spot = ""
    @State private var intention: String?
    @State private var social: String?
    @State private var moodBefore: UInt8?
    @State private var moodAfter: UInt8?
    /// The timeline's points the user set: minutes after consumption to a
    /// level, 0 to 5.
    @State private var timeline: [UInt32: UInt8] = [:]
    @State private var timelineUpdatedMs: Int64?
    /// Targeted symptom to result slug (`helped`, `did_not_help`, `not_rated`).
    @State private var symptoms: [TagRefData: String] = [:]
    @AppStorage(JournalToggles.symptomsKey) private var showSymptoms = false
    @State private var error: String?
    @State private var confirmDelete = false
    @AppStorage(CheckIns.key) private var checkInsOn = false
    /// "Check in later": nil follows the default for the method.
    @State private var checkInChoice: Bool?
    @State private var checkInMinutes = ""
    /// The saved session: `id`, or a new one once saved to hold a note.
    @State private var savedId: String?
    @State private var notes: [Entry<SnippetData>] = []
    @State private var heard: [HeardSuggestion] = []
    @State private var refused: Set<String> = []
    @State private var noteTarget: NoteTarget?

    private let vocab = vocabulary()

    var body: some View {
        let names = CatalogNames(repo)
        let products = repo.products()
            .filter { !$0.data.archived || $0.id == product }
            .map { ($0.id, names.title($0.data)) }
            .sorted { $0.1.title.localizedCaseInsensitiveCompare($1.1.title) == .orderedAscending }
        let tracking = repo.tracking()
        let offered = heard.filter { suggestion in
            switch suggestion.kind {
            case .product: return product.isEmpty && !refused.contains(suggestion.id)
            case .effect: return !effects.contains(suggestion.value) && !refused.contains(suggestion.id)
            }
        }
        Form {
            DatePicker("When", selection: $when)
            if !offered.isEmpty {
                Section("From what you said") {
                    ForEach(offered) { suggestion in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.kind == .product
                                    ? "\(productName(suggestion.value, names)) as the product"
                                    : label(suggestion.value))
                                    .font(.headline)
                                Text("“\(suggestion.words)”").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Add") {
                                switch suggestion.kind {
                                case .product: product = suggestion.value
                                case .effect: effects.insert(suggestion.value)
                                }
                            }
                            .buttonStyle(.borderless)
                            Button("No") { refused.insert(suggestion.id) }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }
            Section("What you had") {
                Picker("Product", selection: $product) {
                    Text("No product").tag("")
                    ForEach(products, id: \.0) { item in
                        let (productId, title) = item
                        Text([title.title, title.brand].filter { !$0.isEmpty }.joined(separator: " · ")).tag(productId)
                    }
                }
                .onChange(of: product) { _, newProduct in
                    let form = repo.product(newProduct)?.form
                    if let usual = repo.usualMethod(form: form) { method = usual }
                }
                Picker("Method", selection: $method) {
                    ForEach(vocab.methods, id: \.self) { Text(label($0)).tag($0) }
                }
                // A hidden dose is saved as it was.
                if repo.tracking().shows(.dose) {
                    HStack {
                        TextField("Dose", text: $dose).keyboardType(.decimalPad)
                        Picker("Unit", selection: $doseUnit) {
                            Text("—").tag("")
                            ForEach(doseUnitsForMethod(method: method), id: \.self) { Text(label($0)).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
            }
            let spots = repo.spots()
            if !spots.isEmpty || !spot.isEmpty {
                Picker("Spot", selection: $spot) {
                    Text("None").tag("")
                    ForEach(spots, id: \.id) { Text($0.data.name).tag($0.id) }
                    if !spot.isEmpty, !spots.contains(where: { $0.id == spot }) {
                        Text("Deleted spot").tag(spot)
                    }
                }
            }
            if tracking.shows(.intention) || tracking.shows(.social) || tracking.shows(.mood) {
                Section("Going in") {
                    if tracking.shows(.intention) {
                        Picker("Intention", selection: $intention) {
                            Text("None").tag(String?.none)
                            ForEach(vocab.intentions, id: \.self) { Text(label($0)).tag(Optional($0)) }
                        }
                    }
                    if tracking.shows(.social) {
                        Picker("Who with", selection: $social) {
                            Text("Not saying").tag(String?.none)
                            ForEach(vocab.social, id: \.self) { Text(label($0)).tag(Optional($0)) }
                        }
                    }
                    if tracking.shows(.mood) {
                        MoodPicker(title: "Mood before", value: $moodBefore)
                    }
                }
            }
            Section("Effects") {
                ForEach(vocab.coreEffects, id: \.self) { effect in
                    Toggle(label(effect), isOn: Binding(
                        get: { effects.contains(effect) },
                        set: { on in if on { effects.insert(effect) } else { effects.remove(effect) } }
                    ))
                }
            }
            // Hidden unless turned on in the Privacy Center; while hidden,
            // saved symptoms are kept unchanged.
            if showSymptoms {
                SymptomsSection(repo: repo, symptoms: $symptoms)
            }
            if tracking.shows(.timeline) {
                TimelineSection(method: method, levels: $timeline, updatedMs: $timelineUpdatedMs)
            }
            if checkInsOn, id == nil {
                let suggested = CheckIns.defaultMinutes([method])
                Section {
                    Toggle("Check in later", isOn: Binding(
                        get: { checkInChoice ?? (suggested != nil) },
                        set: { checkInChoice = $0 }
                    ))
                    if checkInChoice ?? (suggested != nil) {
                        HStack {
                            Text("Minutes after")
                            TextField("\(suggested ?? 60)", text: $checkInMinutes)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } footer: {
                    Text("A reminder that says only \"Quick check-in?\".")
                }
            }
            Section("How was it?") {
                if tracking.shows(.mood) {
                    MoodPicker(title: "Mood after", value: $moodAfter)
                }
                Stepper(rating == 0 ? "No rating" : String(repeating: "★", count: rating), value: $rating, in: 0...5)
                    .accessibilityValue(rating == 0 ? "No rating" : "\(rating) of 5")
                Picker("Have it again?", selection: $wouldRepeat) {
                    Text("Not saying").tag(Bool?.none)
                    Text("Yes").tag(Bool?.some(true))
                    Text("No").tag(Bool?.some(false))
                }
            }
            Section("Notes") {
                ForEach(notes, id: \.id) { note in
                    Button { noteTarget = NoteTarget(id: note.id, voice: nil) } label: {
                        Text(note.data.text).lineLimit(2).foregroundStyle(.primary)
                    }
                }
                Button("Add a note") { addNote(voice: nil) }
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
            if id != nil {
                Button("Delete session", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(id == nil ? "New entry" : "Entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if id != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share")
                }
            }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
        }
        // Shares what's saved, not unsaved edits.
        .sheet(isPresented: $sharing) {
            if let id, let source = shareSource(id) {
                let tracking = repo.tracking()
                let symptomsOn = PrivacySettings().isOn(JournalToggles.symptoms)
                NavigationStack {
                    ShareEntryView(
                        options: sessionShareOptions(source.session, symptomsOn: symptomsOn, tracking: tracking),
                        dateChoice: true
                    ) { chosen, date, mark in sessionShare(source, chosen: chosen, date: date, mark: mark) }
                }
            }
        }
        .confirmationDialog("Delete this session?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let id { try? repo.delete(id) }
                dismiss()
            }
        }
        .onAppear(perform: load)
        // Nothing listens until asked: the mic starts a voice note
        // (docs/design-decisions.md, "One add button").
        .overlay(alignment: .bottomTrailing) {
            Button { addNote(voice: true) } label: {
                Image(systemName: "mic.fill")
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Color.accentColor))
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
            }
            .accessibilityLabel("Add a voice note")
            .padding(20)
        }
        .sheet(item: $noteTarget, onDismiss: refreshNotes) { target in
            NavigationStack {
                NoteEditor(repo: repo, id: target.id, session: savedId, startVoice: target.voice)
            }
        }
    }

    /// A note belongs to a saved session, so a new one is saved first; the
    /// editor stays open (as on Android).
    private func addNote(voice: Bool?) {
        if savedId == nil {
            guard let session = build() else { return }
            do {
                let newId = try repo.saveSession(id: nil, session)
                savedId = newId
                loaded = repo.session(newId)
            } catch {
                self.error = "The session couldn't be saved. Try again."
                return
            }
        }
        noteTarget = NoteTarget(id: nil, voice: voice)
    }

    /// The session's notes, and what their words name.
    private func refreshNotes() {
        guard let savedId else { return }
        notes = repo.sessionNotes(savedId)
        let text = notes.map(\.data.text).joined(separator: "\n")
        heard = text.isEmpty ? [] : heardSuggestions(
            text: text,
            products: repo.productsInText(text),
            tags: repo.suggestTags(text),
            coreEffects: vocab.coreEffects
        )
    }

    private func productName(_ productId: String, _ names: CatalogNames) -> String {
        guard let data = repo.product(productId) else { return "" }
        let title = names.title(data)
        return [title.title, title.brand].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load() {
        if method.isEmpty { method = vocab.methods.first ?? "" }
        if savedId == nil, let id {
            savedId = id
            refreshNotes()
        }
        if id == nil, loaded == nil, spot.isEmpty, let spotForNew { spot = spotForNew }
        guard let id, loaded == nil, let session = repo.session(id) else { return }
        loaded = session
        when = Date(timeIntervalSince1970: Double(session.when.unixMs) / 1000)
        if let line = session.lines.first {
            product = line.product ?? ""
            method = line.method
            dose = line.doseMilli.map { Self.amount($0) } ?? ""
            doseUnit = line.doseUnit ?? ""
        }
        effects = Set(session.effects.compactMap { item -> String? in
            if case let .builtin(slug) = item.tag { return slug }
            return nil
        })
        rating = Int(session.rating ?? 0)
        wouldRepeat = session.wouldRepeat
        spot = session.spot ?? ""
        intention = session.intention
        social = session.social
        moodBefore = session.moodBefore
        moodAfter = session.moodAfter
        timeline = Dictionary(session.timelineLevels.map { ($0.minute, $0.level) }, uniquingKeysWith: { first, _ in first })
        timelineUpdatedMs = session.timelineUpdatedMs
        symptoms = Dictionary(session.symptoms.map { ($0.tag, $0.result) }, uniquingKeysWith: { first, _ in first })
    }

    private func save() {
        guard let session = build() else { return }
        do {
            let saved = try repo.saveSession(id: savedId, session)
            // The check-in, when chosen, from the session's time.
            let suggested = CheckIns.defaultMinutes([method])
            let minutes = Int(checkInMinutes) ?? suggested ?? 60
            if checkInsOn, id == nil, checkInChoice ?? (suggested != nil), minutes > 0,
               let at = CheckIns.fireDate(sessionMs: session.when.unixMs, minutes: minutes) {
                Task { await CheckIns.shared.schedule(session: saved, at: at) }
            }
            dismiss()
        } catch {
            self.error = "The session couldn't be saved. Try again."
        }
    }

    /// The session as the editor holds it, or nil (with `error` set) when a
    /// field doesn't read.
    private func build() -> SessionData? {
        let doseText = dose.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        var doseMilli: Int64?
        if !doseText.isEmpty {
            guard let value = Double(doseText), value >= 0 else {
                error = "The dose isn't a number."
                return nil
            }
            doseMilli = Int64((value * 1000).rounded())
        }
        var line = loaded?.lines.first ?? ProductLineData(
            lineId: nil, product: nil, method: method, doseMilli: nil, doseUnit: nil, purchaseId: nil, purchaseLineId: nil, shop: nil
        )
        line.product = product.isEmpty ? nil : product
        line.method = method
        line.doseMilli = doseMilli
        line.doseUnit = doseMilli == nil || doseUnit.isEmpty ? nil : doseUnit
        var session = loaded ?? SessionData(
            when: LocalTimeData(unixMs: 0, utcOffsetMin: 0), lines: [], activity: nil, intention: nil, moodBefore: nil,
            social: nil, effects: [], onsetMin: nil, peakMin: nil, durationMin: nil, moodAfter: nil, rating: nil,
            wouldRepeat: nil, spot: nil, symptoms: [], attachments: []
        )
        session.when = LocalTimeData(
            unixMs: Int64(when.timeIntervalSince1970 * 1000),
            utcOffsetMin: Int16(TimeZone.current.secondsFromGMT(for: when) / 60)
        )
        session.lines = [line] + (loaded?.lines.dropFirst().map { $0 } ?? [])
        // Effects this screen shows are set here; custom ones are kept.
        let kept = session.effects.filter { tagIntensity in
            if case let .builtin(slug) = tagIntensity.tag { return !vocab.coreEffects.contains(slug) }
            return true
        }
        let previous = Dictionary(session.effects.compactMap { item -> (String, Int64)? in
            if case let .builtin(slug) = item.tag { return (slug, item.value) }
            return nil
        }, uniquingKeysWith: { first, _ in first })
        session.effects = kept + vocab.coreEffects.filter(effects.contains).map {
            TagIntensity(tag: .builtin(slug: $0), value: previous[$0] ?? 3)
        }
        session.rating = rating == 0 ? nil : UInt8(rating)
        session.wouldRepeat = wouldRepeat
        session.spot = spot.isEmpty ? nil : spot
        // Hidden fields hold what was loaded, so they're saved unchanged.
        session.intention = intention
        session.social = social
        session.moodBefore = moodBefore
        session.moodAfter = moodAfter
        session.timelineLevels = timeline.keys.sorted().map { TimelineLevelData(minute: $0, level: timeline[$0] ?? 0) }
        session.timelineUpdatedMs = timeline.isEmpty ? nil : timelineUpdatedMs
        // In the order they were saved, then any new ones.
        let savedOrder = (loaded?.symptoms ?? []).map(\.tag).filter { symptoms[$0] != nil }
        let added = symptoms.keys.filter { !savedOrder.contains($0) }.sorted { "\($0)" < "\($1)" }
        session.symptoms = (savedOrder + added).map { SymptomData(tag: $0, result: symptoms[$0] ?? "not_rated") }
        return session
    }

    /// What a share of the saved session draws on.
    private func shareSource(_ id: String) -> SessionShareSource? {
        guard let session = repo.session(id) else { return nil }
        let names = CatalogNames(repo)
        let productIds = Array(NSOrderedSet(array: session.lines.compactMap(\.product))) as? [String] ?? []
        let products = productIds.compactMap { repo.product($0) }
        let strainNames = Dictionary(uniqueKeysWithValues: repo.strains().map { ($0.id, $0.data.name) })
        let strainIds = Array(NSOrderedSet(array: products.flatMap(\.strains))) as? [String] ?? []
        return SessionShareSource(
            session: session,
            products: products.map { product in
                let title = names.title(product)
                return [title.brand, title.title].filter { !$0.isEmpty }.joined(separator: " ")
            },
            strains: strainIds.compactMap { strainNames[$0] },
            effectNames: Dictionary(uniqueKeysWithValues: repo.tags(category: "effect").map { ($0.id, $0.data.name) }),
            spot: session.spot.flatMap { spot in repo.spots().first { $0.id == spot }?.data.name },
            notes: repo.sessionNotes(id).map(\.data.text),
            symptomNames: Dictionary(uniqueKeysWithValues: repo.tags(category: "symptom").map { ($0.id, $0.data.name) }),
            showDose: repo.tracking().shows(.dose)
        )
    }

    static func amount(_ milli: Int64) -> String {
        let value = Double(milli) / 1000
        return value == value.rounded() ? String(Int64(value)) : String(value)
    }
}

/// A note to open over the entry editor; `id` nil for a new one.
private struct NoteTarget: Identifiable {
    let id: String?
    /// True for the mic button: listen at once.
    let voice: Bool?
}

/// One "From what you said" suggestion: a product (by ID) or a built-in
/// effect (by slug), with the words it came from.
struct HeardSuggestion: Identifiable, Equatable {
    enum Kind: String { case product, effect }
    let kind: Kind
    let value: String
    let words: String
    var id: String { "\(kind.rawValue):\(value)" }
}

/// What a session's notes name: the products the core finds in `text`,
/// then the core effects its tag suggestions mention (the editor shows the
/// built-in effects only, as its Effects section does).
func heardSuggestions(text: String, products: [ProductMention], tags: [TagSuggestion], coreEffects: [String]) -> [HeardSuggestion] {
    let found = products.map {
        HeardSuggestion(kind: .product, value: $0.id, words: quoteSpan(text, $0.start, $0.end))
    }
    let effects = tags.compactMap { tag -> HeardSuggestion? in
        guard tag.category == "effect", case let .builtin(slug) = tag.tag, coreEffects.contains(slug) else { return nil }
        return HeardSuggestion(kind: .effect, value: slug, words: quoteSpan(text, tag.start, tag.end))
    }
    return found + effects
}

/// The words of `text` between two UTF-16 offsets (the core's spans).
func quoteSpan(_ text: String, _ start: UInt32, _ end: UInt32) -> String {
    let utf16 = text.utf16
    let from = min(Int(start), utf16.count)
    let to = max(from, min(Int(end), utf16.count))
    return String(utf16[utf16.index(utf16.startIndex, offsetBy: from)..<utf16.index(utf16.startIndex, offsetBy: to)]) ?? ""
}

/// A mood from 1 (low) to 5 (great), as Android's scale, or none.
struct MoodPicker: View {
    let title: String
    @Binding var value: UInt8?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Picker(title, selection: $value) {
                Text("–").tag(UInt8?.none)
                ForEach(UInt8(1)...UInt8(5), id: \.self) { Text("\($0)").tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack {
                Text("Low")
                Spacer()
                Text("Great")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
