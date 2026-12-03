// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

// The journal (docs/roadmap.md, "iOS", I3): sessions and products, read and
// written through the core.

import SwiftUI
import TerpoirCore

struct JournalHome: View {
    @StateObject private var repo: JournalRepository
    let onLock: () -> Void
    let masterWrappedByRecovery: @MainActor () throws -> Data

    init(journal: Journal, onLock: @escaping () -> Void, masterWrappedByRecovery: @escaping @MainActor () throws -> Data) {
        _repo = StateObject(wrappedValue: JournalRepository(journal: journal))
        self.onLock = onLock
        self.masterWrappedByRecovery = masterWrappedByRecovery
    }

    @State private var tab = 0
    /// The home tour (HomeTour.swift): once, then from "Show me around".
    @State private var touring = !OnboardingFlags().homeTourSeen
    @State private var sample = false
    @State private var productsTouring = false
    @ObservedObject private var checkIns = CheckIns.shared
    @AppStorage(FolderSync.key) private var folderSyncOn = false
    @ObservedObject private var spotWatch = SpotWatch.shared
    @AppStorage(SpotWatch.notifyKey) private var notifyOn = false
    /// A widget, control or quick action asked for a new note or entry; it
    /// opens here, so only once the journal is unlocked.
    @ObservedObject private var capture = CaptureRequests.shared
    @AppStorage(SpotWatch.promptsKey) private var promptsOn = false
    @AppStorage(SpotWatch.namesKey) private var alertNames = false
    @AppStorage(SpotWatch.detailsKey) private var alertDetails = false

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { SessionsList(repo: repo, onLock: onLock) }
                .tabItem { Label("Sessions", systemImage: "list.bullet") }
                .tag(0)
            NavigationStack { ProductsList(repo: repo, onLock: onLock) }
                .tabItem { Label("Products", systemImage: "leaf") }
                .tag(1)
            NavigationStack {
                DataView(repo: repo, masterWrappedByRecovery: masterWrappedByRecovery) {
                    tab = 0
                    touring = true
                    // Both tours replay: the Products tour on that tab's next opening.
                    OnboardingFlags().productsTourSeen = false
                }
            }
                .tabItem { Label("Your data", systemImage: "externaldrive") }
                .tag(2)
        }
        .overlay {
            if touring {
                HomeTourView(onDone: endTour) {
                    endTour()
                    sample = true
                }
            } else if productsTouring {
                HomeTourView(steps: productsTourSteps, onDone: endProductsTour)
            }
        }
        // The Products tour, the first time that tab opens after the home tour.
        .onChange(of: tab) { _, shown in
            if shown == 1, !touring, !OnboardingFlags().productsTourSeen { productsTouring = true }
        }
        .sheet(isPresented: Binding(get: { capture.pending != nil }, set: { if !$0 { capture.pending = nil } })) {
            NavigationStack {
                switch capture.pending {
                case .note: NoteEditor(repo: repo, id: nil)
                case .entry: SessionEditor(repo: repo, id: nil)
                case nil: EmptyView()
                }
            }
        }
        .sheet(isPresented: $sample) {
            NavigationStack { SampleSessionView() }
        }
        // A tapped check-in reminder, after unlock.
        .sheet(isPresented: Binding(get: { checkIns.opened != nil }, set: { if !$0 { checkIns.opened = nil } })) {
            if let session = checkIns.opened {
                NavigationStack { CheckInView(repo: repo, session: session) }
            }
        }
        // Folder sync: on unlock (this view appearing) and a few seconds after
        // edits, while the app is open; never in the background.
        .task(id: folderSyncOn ? repo.revision : -1) {
            guard folderSyncOn else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            try? repo.syncThroughFolder(FolderSync.shared, masterWrappedByRecovery: masterWrappedByRecovery)
        }
        // "Notify me" and purchase reminders: what iOS watches is replaced on
        // unlock and after edits, the nearest first when a fix is allowed.
        // A tier turned on rebuilds the notification cache too.
        .task(id: "\(notifyOn || promptsOn ? repo.revision : -1) \(alertNames) \(alertDetails)") {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            var fix: CurrentLocation.Fix?
            if spotWatch.canWatch { fix = try? await CurrentLocation().get(precise: false) }
            spotWatch.refresh(repo: repo, near: fix)
        }
        // A purchase reminder, or "Log a purchase" at a Re-up Spot, opens the
        // receipt scan directly.
        .fullScreenCover(isPresented: $spotWatch.openPurchases) {
            ReceiptScanFlow(repo: repo) { spotWatch.openPurchases = false }
        }
    }

    private func endProductsTour() {
        productsTouring = false
        OnboardingFlags().productsTourSeen = true
    }

    private func endTour() {
        touring = false
        OnboardingFlags().homeTourSeen = true
    }
}

/// The names products are shown with: brands and strains by ID.
struct CatalogNames {
    let brands: [String: String]
    let strains: [String: String]

    /// Hidden brands or strains are left out of titles (as on Android).
    @MainActor
    init(_ repo: JournalRepository) {
        let tracking = repo.tracking()
        brands = tracking.shows(.brand) ? Dictionary(uniqueKeysWithValues: repo.brands().map { ($0.id, $0.data.name) }) : [:]
        strains = tracking.shows(.strain) ? Dictionary(uniqueKeysWithValues: repo.strains().map { ($0.id, $0.data.name) }) : [:]
    }

    func title(_ product: ProductData) -> ProductTitle {
        productTitle(
            name: product.name,
            strains: product.strains.compactMap { strains[$0] },
            brand: product.brand.flatMap { brands[$0] },
            form: product.form.map(label)
        )
    }
}

struct LockButton: View {
    let onLock: () -> Void
    var body: some View {
        Button(action: onLock) { Image(systemName: "lock") }
            .accessibilityLabel("Lock")
    }
}

// MARK: - Sessions

struct SessionsList: View {
    @ObservedObject var repo: JournalRepository
    let onLock: () -> Void
    @State private var editing: EditTarget?
    @AppStorage(InsightsToggle.key) private var insightsOn = false
    @AppStorage(ShowNearby.key) private var showNearby = false
    @State private var near: NearbySpot?
    @State private var needsLocation = false
    @State private var dismissedSpots: Set<String> = []
    @State private var location = CurrentLocation()
    @ObservedObject private var spotWatch = SpotWatch.shared

    var body: some View {
        let _ = repo.revision
        // A tapped "Did you hit a spot?" shows the nearby spot as "Show nearby" does.
        let showNear = showNearby || spotWatch.alertTapped
        let names = CatalogNames(repo)
        let products = Dictionary(uniqueKeysWithValues: repo.products().map { ($0.id, $0.data) })
        // One timeline, as on Android: sessions and standalone notes, newest first.
        let timeline: [TimelineItem] = (
            repo.sessions().map { TimelineItem.session($0) } + repo.standaloneNotes().map { TimelineItem.note($0) }
        ).sorted { $0.unixMs > $1.unixMs }
        List {
            // "Show nearby saved spots": one fix when the journal opens.
            if showNearby, needsLocation {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Showing nearby spots needs location while Terpoir is open.")
                    Button("Allow location") { Task { await checkNearby(ask: true) } }
                }
            }
            if showNear, let near, !dismissedSpots.contains(near.id) {
                HStack {
                    Text("You're near \(near.name)").font(.headline)
                    Spacer()
                    if near.reUp {
                        Button { spotWatch.openPurchases = true } label: {
                            Label("Purchase", systemImage: "bag")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Log a purchase")
                    }
                    Button { editing = EditTarget(id: nil, spot: near.id) } label: {
                        Label("Session", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Log a session here")
                }
                // Dismissed spots are held in memory only.
                .swipeActions { Button("Dismiss") { dismissedSpots.insert(near.id) } }
            }
            if timeline.isEmpty {
                Text("Nothing yet. Tap + to log an entry.").foregroundStyle(.secondary)
            }
            ForEach(timeline) { item in
                switch item {
                case let .session(entry):
                    Button { editing = EditTarget(id: entry.id) } label: {
                        SessionRow(session: entry.data, products: products, names: names)
                    }
                    .foregroundStyle(.primary)
                case let .note(entry):
                    Button { editing = EditTarget(id: entry.id, note: true) } label: {
                        NoteRow(note: entry.data)
                    }
                    .foregroundStyle(.primary)
                    // A note written while the journal was locked: someone
                    // holding the phone could have added it, so it's kept
                    // or discarded by the user (as on Android).
                    if entry.data.addedWhileLocked {
                        HStack {
                            Text("Added while locked").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Keep") {
                                var kept = entry.data
                                kept.addedWhileLocked = false
                                _ = try? repo.saveNote(id: entry.id, kept)
                            }
                            Button("Discard", role: .destructive) { try? repo.delete(entry.id) }
                        }
                        .buttonStyle(.borderless)
                        .font(.footnote)
                    }
                }
            }
        }
        .navigationTitle("Sessions")
        .task(id: showNear) { if showNear { await checkNearby(ask: false) } }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { LockButton(onLock: onLock) }
            if insightsOn {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { InsightsView(repo: repo) } label: { Image(systemName: "lightbulb") }
                        .accessibilityLabel("Insights")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // One add button (docs/design-decisions.md): a new entry,
                // which holds its notes.
                Button { editing = EditTarget(id: nil) } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New entry")
            }
        }
        .sheet(item: $editing) { target in
            NavigationStack {
                if target.note {
                    NoteEditor(repo: repo, id: target.id)
                } else {
                    SessionEditor(repo: repo, id: target.id, spotForNew: target.spot)
                }
            }
        }
    }

    /// One approximate fix, compared with the spots in the core; nothing is
    /// kept. Without permission, it asks only when `ask` (the card's button).
    private func checkNearby(ask: Bool) async {
        if location.allowed == nil && !ask {
            needsLocation = true
            return
        }
        needsLocation = false
        guard let fix = try? await location.get(precise: false) else {
            needsLocation = location.allowed != true
            return
        }
        near = repo.spotsNear(fix).first
    }
}

/// A session or a standalone note in the journal's timeline.
enum TimelineItem: Identifiable {
    case session(Entry<SessionData>)
    case note(Entry<SnippetData>)

    var id: String {
        switch self {
        case let .session(entry): return entry.id
        case let .note(entry): return entry.id
        }
    }

    var unixMs: Int64 {
        switch self {
        case let .session(entry): return entry.data.when.unixMs
        case let .note(entry): return entry.data.at.unixMs
        }
    }
}

struct NoteRow: View {
    let note: SnippetData

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(SessionRow.when(note.at)).font(.headline)
            Text(note.text).font(.subheadline).lineLimit(2)
        }
        .accessibilityLabel("Note, \(SessionRow.when(note.at)): \(note.text)")
    }
}

struct SessionRow: View {
    let session: SessionData
    let products: [String: ProductData]
    let names: CatalogNames

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.when(session.when)).font(.headline)
            let had = session.lines.compactMap { $0.product.flatMap { products[$0] }.map { names.title($0).title } }
            if !had.isEmpty {
                Text(had.joined(separator: ", ")).font(.subheadline)
            }
            if let rating = session.rating {
                Text(String(repeating: "★", count: Int(rating))).font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("Rated \(rating) of 5")
            }
        }
    }

    static func when(_ time: LocalTimeData) -> String {
        let date = Date(timeIntervalSince1970: Double(time.unixMs) / 1000)
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.timeZone = TimeZone(secondsFromGMT: Int(time.utcOffsetMin) * 60)
        return formatter.string(from: date)
    }
}

// MARK: - Products

/// The Products tab's lists, as Android's catalog switcher (Spots come later).
enum Catalog: String, CaseIterable, Identifiable {
    case products = "Products", strains = "Strains", brands = "Brands", spots = "Spots"
    var id: Self { self }
}

struct ProductsList: View {
    @ObservedObject var repo: JournalRepository
    let onLock: () -> Void
    @State private var catalog = Catalog.products
    @State private var editing: EditTarget?

    var body: some View {
        let _ = repo.revision
        List {
            Picker("Show", selection: $catalog) {
                ForEach(shownCatalogs) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            switch catalog {
            case .products: productRows
            case .strains: strainRows
            case .brands: brandRows
            case .spots: spotRows
            }
        }
        .navigationTitle(catalog.rawValue)
        // A list whose data point was just hidden goes back to Products.
        .onChange(of: shownCatalogs) { _, shown in
            if !shown.contains(catalog) { catalog = .products }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { LockButton(onLock: onLock) }
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = EditTarget(id: nil, catalog: catalog) } label: { Image(systemName: "plus") }
                    .accessibilityLabel(newLabel)
            }
        }
        .sheet(item: $editing) { target in
            NavigationStack {
                switch target.catalog {
                case .products: ProductEditor(repo: repo, id: target.id)
                case .strains: StrainEditor(repo: repo, id: target.id)
                case .brands: BrandEditor(repo: repo, id: target.id)
                case .spots: SpotEditor(repo: repo, id: target.id)
                }
            }
        }
    }

    /// "What I track": hidden strains or brands lose their lists.
    @MainActor private var shownCatalogs: [Catalog] {
        let tracking = repo.tracking()
        return Catalog.allCases.filter {
            switch $0 {
            case .products: return true
            case .strains: return tracking.shows(.strain)
            case .brands: return tracking.shows(.brand)
            case .spots: return true
            }
        }
    }

    private var newLabel: String {
        switch catalog {
        case .products: return "New product"
        case .strains: return "New strain"
        case .brands: return "New brand"
        case .spots: return "New spot"
        }
    }

    @MainActor @ViewBuilder private var productRows: some View {
        let names = CatalogNames(repo)
        // The Products page's order: by card title (maintainer, 2026-11-13).
        let products = repo.products()
            .filter { !$0.data.archived }
            .map { ($0, names.title($0.data)) }
            .sorted { $0.1.title.localizedCaseInsensitiveCompare($1.1.title) == .orderedAscending }
        if products.isEmpty {
            Text("No products yet. Tap + to add one.").foregroundStyle(.secondary)
        }
        ForEach(products, id: \.0.id) { item in
            let (entry, title) = item
            Button { editing = EditTarget(id: entry.id, catalog: .products) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title.title).font(.headline)
                        Spacer()
                        if !title.brand.isEmpty {
                            Text(title.brand).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if !title.detail.isEmpty {
                        Text(title.detail).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .foregroundStyle(.primary)
        }
    }

    @MainActor @ViewBuilder private var strainRows: some View {
        let strains = repo.strains()
        if strains.isEmpty {
            Text("No strains yet. Tap + to add one.").foregroundStyle(.secondary)
        }
        ForEach(strains, id: \.id) { strain in
            CatalogRow(name: strain.data.name, detail: strain.data.strainType.map(label) ?? "") {
                editing = EditTarget(id: strain.id, catalog: .strains)
            }
        }
    }

    @MainActor @ViewBuilder private var spotRows: some View {
        let spots = repo.spots()
        let custom = Dictionary(uniqueKeysWithValues: repo.tags(category: spotPurposeCategory).map { ($0.id, $0.data.name) })
        if spots.isEmpty {
            Text("No spots yet. Tap + to add one.").foregroundStyle(.secondary)
        }
        ForEach(spots, id: \.id) { spot in
            CatalogRow(name: spot.data.name, detail: spot.data.purposes.map { tagLabel($0, custom) }.joined(separator: ", ")) {
                editing = EditTarget(id: spot.id, catalog: .spots)
            }
        }
    }

    @MainActor @ViewBuilder private var brandRows: some View {
        let brands = repo.brands()
        if brands.isEmpty {
            Text("No brands yet. Tap + to add one.").foregroundStyle(.secondary)
        }
        ForEach(brands, id: \.id) { brand in
            CatalogRow(name: brand.data.name, detail: "") {
                editing = EditTarget(id: brand.id, catalog: .brands)
            }
        }
    }
}

/// A strain or brand in its list: the name, and a detail on the right.
struct CatalogRow: View {
    let name: String
    let detail: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                Text(name)
                Spacer()
                if !detail.isEmpty { Text(detail).foregroundStyle(.secondary) }
            }
        }
        .foregroundStyle(.primary)
    }
}

/// What an editor sheet opens: a record by ID, or a new one (nil).
struct EditTarget: Identifiable {
    let id: String?
    /// A new entry's spot, from "You're near".
    var spot: String?
    var catalog = Catalog.products
    /// Opens a note rather than a session.
    var note = false
}
