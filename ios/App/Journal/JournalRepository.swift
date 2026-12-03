// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import Foundation
import TerpoirCore

/// A record and its ID.
struct Entry<T> {
    let id: String
    let data: T
}

/// The open journal, for the screens (as Android's `JournalRepository`).
/// Every read and write goes to the core; this only lists and sorts.
@MainActor
final class JournalRepository: ObservableObject {
    private let journal: Journal

    /// Bumped after every write, so screens read again.
    @Published private(set) var revision = 0

    init(journal: Journal) {
        self.journal = journal
    }

    private var now: UInt64 { UInt64(Date().timeIntervalSince1970 * 1000) }

    private func all<T>(_ type: RecordType, _ get: (String) throws -> T?) -> [Entry<T>] {
        ((try? journal.list(recordType: type)) ?? []).compactMap { id in
            guard let data = try? get(id) else { return nil }
            return Entry(id: id, data: data)
        }
    }

    /// Newest first.
    func sessions() -> [Entry<SessionData>] {
        all(.session) { try self.journal.getSession(id: $0) }.sorted { $0.data.when.unixMs > $1.data.when.unixMs }
    }

    func products() -> [Entry<ProductData>] { all(.product) { try self.journal.getProduct(id: $0) } }

    /// By name.
    func brands() -> [Entry<BrandData>] {
        all(.brand) { try self.journal.getBrand(id: $0) }.sorted { $0.data.name.localizedCaseInsensitiveCompare($1.data.name) == .orderedAscending }
    }

    /// By name.
    func strains() -> [Entry<StrainData>] {
        all(.strain) { try self.journal.getStrain(id: $0) }.sorted { $0.data.name.localizedCaseInsensitiveCompare($1.data.name) == .orderedAscending }
    }

    /// Custom tags of one category (`terpene`, `effect`...), by name (as
    /// Android's `tags`).
    func tags(category: String) -> [Entry<TagData>] {
        all(.tag) { try self.journal.getTag(id: $0) }
            .filter { $0.data.category == category }
            .sorted { $0.data.name.localizedCaseInsensitiveCompare($1.data.name) == .orderedAscending }
    }

    func session(_ id: String) -> SessionData? { try? journal.getSession(id: id) }
    func snippet(_ id: String) -> SnippetData? { try? journal.getSnippet(id: id) }

    /// Notes not on a session, newest first (as Android's `standaloneSnippets`).
    func standaloneNotes() -> [Entry<SnippetData>] {
        all(.snippet) { try self.journal.getSnippet(id: $0) }
            .filter { $0.data.session == nil }
            .sorted { $0.data.at.unixMs > $1.data.at.unixMs }
    }

    @discardableResult
    func saveNote(id: String?, _ data: SnippetData) throws -> String {
        defer { revision += 1 }
        return try journal.saveSnippet(id: id, snippet: data, nowMs: now)
    }

    /// Insights, worked out by the core from the journal each time.
    func insights() -> [InsightData] { (try? journal.insights()) ?? [] }
    func shopInsights() -> [ShopInsightData] { (try? journal.shopInsights()) ?? [] }
    func timelineInsights() -> [TimelineInsightData] { (try? journal.timelineInsights()) ?? [] }

    func setInsightFeedback(key: String, _ feedback: InsightFeedback) throws {
        defer { revision += 1 }
        try journal.setInsightFeedback(key: key, feedback: feedback, nowMs: now)
    }

    /// Insights' off-action: what was dismissed or hidden, on every device.
    func forgetInsightFeedback() throws {
        defer { revision += 1 }
        try journal.forgetInsightFeedback(nowMs: now)
    }

    /// A session's notes, oldest first (as Android's `sessionSnippets`).
    func sessionNotes(_ session: String) -> [Entry<SnippetData>] {
        all(.snippet) { try self.journal.getSnippet(id: $0) }
            .filter { $0.data.session == session }
            .sorted { $0.data.at.unixMs < $1.data.at.unixMs }
    }

    /// The user's products that `text` names, for "From what you said"
    /// (the core matches them, on the device).
    func productsInText(_ text: String) -> [ProductMention] {
        (try? journal.productsInText(text: text)) ?? []
    }

    /// Keyword tag suggestions for `text`, matched on the device by the core.
    func suggestTags(_ text: String) -> [TagSuggestion] {
        (try? journal.suggestTags(text: text)) ?? []
    }
    func product(_ id: String) -> ProductData? { try? journal.getProduct(id: id) }

    /// Products that look like this one: by scanned code first, then by
    /// name and brand (`Journal::find_products`).
    func findProducts(name: String?, brand: String?, codes: [String]) -> [ProductMatch] {
        (try? journal.findProducts(name: name, brand: brand, codes: codes)) ?? []
    }

    /// The saved shop a receipt's header names, by name, phone or licence
    /// number (`Journal::match_receipt_shop`); location is never used.
    func matchReceiptShop(rows: [String]) -> ReceiptShopMatch? {
        try? journal.matchReceiptShop(rows: rows)
    }

    /// Products, brands and strains a receipt line may be, best first; an
    /// `exact` product is one this line was linked to before.
    func suggestForReceiptItem(_ text: String, spot: String?) -> [ScanSuggestion] {
        (try? journal.suggestForReceiptItem(text: text, spot: spot)) ?? []
    }

    /// Links a receipt line's text to a product, so the next receipt
    /// printing it links on its own.
    func learnReceiptName(product: String, line: String) throws {
        try journal.learnReceiptName(product: product, lineText: line, nowMs: now)
    }

    /// Forgets a name a product learned from receipts, at once.
    func forgetReceiptName(product: String, line: String) throws {
        defer { revision += 1 }
        _ = try journal.forgetReceiptName(product: product, lineText: line, nowMs: now)
    }

    /// Keeps a confirmed shop's phone and licence numbers from its receipt.
    func rememberReceiptShop(spot: String, rows: [String]) throws {
        defer { revision += 1 }
        _ = try journal.rememberReceiptShop(spot: spot, rows: rows, nowMs: now)
    }

    /// The journal's brands and strains a label names in full.
    func namesOnLabel(_ text: String) -> [LabelName] {
        (try? journal.namesOnLabel(text: text)) ?? []
    }
    func strain(_ id: String) -> StrainData? { try? journal.getStrain(id: id) }
    func brand(_ id: String) -> BrandData? { try? journal.getBrand(id: id) }

    @discardableResult
    func saveSession(id: String?, _ data: SessionData) throws -> String {
        defer { revision += 1 }
        return try journal.saveSession(id: id, session: data, nowMs: now)
    }

    @discardableResult
    func saveProduct(id: String?, _ data: ProductData) throws -> String {
        defer { revision += 1 }
        return try journal.saveProduct(id: id, product: data, nowMs: now)
    }

    @discardableResult
    func saveBrand(id: String?, _ data: BrandData) throws -> String {
        defer { revision += 1 }
        return try journal.saveBrand(id: id, brand: data, nowMs: now)
    }

    @discardableResult
    func saveTag(id: String?, _ data: TagData) throws -> String {
        defer { revision += 1 }
        return try journal.saveTag(id: id, tag: data, nowMs: now)
    }

    @discardableResult
    func saveStrain(id: String?, _ data: StrainData) throws -> String {
        defer { revision += 1 }
        return try journal.saveStrain(id: id, strain: data, nowMs: now)
    }

    /// The saved "Look up on the web" sites, by name.
    func lookupSites() -> [LookupSiteData] { (try? journal.lookupSites()) ?? [] }

    func saveLookupSite(name: String, template: String) throws {
        defer { revision += 1 }
        _ = try journal.saveLookupSite(id: nil, name: name, template: template, nowMs: now)
    }

    func deleteLookupSite(_ id: String) throws {
        defer { revision += 1 }
        try journal.deleteLookupSite(id: id, nowMs: now)
    }

    /// The user's MapTiler key, kept in this device's encrypted metadata only.
    func mapTilerKey() -> String? {
        (try? journal.maptilerKey()) ?? nil
    }

    /// Saves (or, with nil, deletes) the MapTiler key; never synced or exported.
    func setMapTilerKey(_ key: String?) throws {
        try journal.setMaptilerKey(key: key)
    }

    /// "Look up on the web"'s off-action: every saved site, on every device.
    func forgetLookupSites() throws {
        defer { revision += 1 }
        try journal.forgetLookupSites(nowMs: now)
    }

    /// For each of `names`, the journal's strain by that name, or "" where
    /// there's none. Nothing is created.
    func existingStrainIds(named names: [String]) -> [String] {
        (try? journal.strainIdsNamed(names: names)) ?? names.map { _ in "" }
    }

    /// Strain IDs for `names`: existing strains by the core's name matching,
    /// new ones saved.
    func strainIds(named names: [String]) throws -> [String] {
        let found = try journal.strainIdsNamed(names: names)
        defer { revision += 1 }
        return try zip(names, found).map { name, id in
            id.isEmpty ? try journal.saveStrain(id: nil, strain: StrainData.named(name), nowMs: now) : id
        }
    }

    /// The whole journal as an encrypted export; only the recovery key
    /// opens it.
    func exportArchive(masterWrappedByRecovery: Data) throws -> Data {
        try journal.exportArchive(masterWrappedByRecovery: masterWrappedByRecovery)
    }

    /// The whole journal as readable files (`terpoir.json` and CSVs) in
    /// one ZIP, made by the core, the same file Android saves.
    /// Unencrypted: offered only behind a warning.
    func exportPlaintextZip() throws -> Data {
        try journal.exportPlaintextZip(nowMs: now)
    }

    /// An export file was from a newer app version; nothing was imported.
    struct NewerAppNeeded: Error {}

    /// Merges an export of this same journal into it (as on Android);
    /// returns how many records were added or updated.
    func importArchive(_ bytes: Data) throws -> UInt64 {
        let archive = try readExportArchive(archive: bytes)
        // Checked before anything changes, so a file from a newer app is
        // refused whole rather than imported partly.
        if try journal.checkExportArchive(archive: archive).newerFormatBlobs > 0 { throw NewerAppNeeded() }
        defer { revision += 1 }
        return try archive.blobs.reduce(0) { $0 + (try journal.importSyncBlob(bytes: $1, nowMs: now)).records }
    }

    /// Purchases that include `product`, newest first (as Android's
    /// `purchasesOf`).
    func purchases(of product: String) -> [Entry<PurchaseData>] {
        all(.purchase) { try self.journal.getPurchase(id: $0) }
            .filter { $0.data.lines.contains { $0.product == product } }
            .sorted { $0.data.when.unixMs > $1.data.when.unixMs }
    }

    @discardableResult
    func savePurchase(id: String?, _ data: PurchaseData) throws -> String {
        defer { revision += 1 }
        return try journal.savePurchase(id: id, purchase: data, nowMs: now)
    }

    /// Syncs through the chosen folder (Sync/FolderSync.swift); the screens
    /// refresh when something came in.
    @discardableResult
    func syncThroughFolder(_ folder: FolderSync, masterWrappedByRecovery: () throws -> Data) throws -> FolderSync.Outcome? {
        let outcome = try folder.sync(journal: journal, masterWrappedByRecovery: masterWrappedByRecovery)
        if let outcome, outcome.imported > 0 { revision += 1 }
        return outcome
    }

    /// By name.
    func spots() -> [Entry<SpotData>] {
        all(.spot) { try self.journal.getSpot(id: $0) }
            .sorted { $0.data.name.localizedCaseInsensitiveCompare($1.data.name) == .orderedAscending }
    }

    func spot(_ id: String) -> SpotData? { try? journal.getSpot(id: id) }

    /// Saved spots near a fix, closest first; decided in the core
    /// (`Journal::spots_near`). The fix isn't stored.
    func spotsNear(_ fix: CurrentLocation.Fix) -> [NearbySpot] {
        (try? journal.spotsNear(latE7: fix.latE7, lonE7: fix.lonE7, accuracyM: fix.accuracyM)) ?? []
    }

    /// Spots with coordinates, for "Notify me" (`Journal::spot_alerts`).
    func spotAlerts() -> [SpotAlert] {
        (try? journal.spotAlerts()) ?? []
    }

    /// Re-up Spots opted in to purchase reminders, where they are only
    /// (`Journal::purchase_prompt_fences`).
    func purchasePromptFences() -> [PromptFence] {
        (try? journal.purchasePromptFences()) ?? []
    }

    @discardableResult
    func saveSpot(id: String?, _ data: SpotData) throws -> String {
        defer { revision += 1 }
        return try journal.saveSpot(id: id, spot: data, nowMs: now)
    }

    /// A shop known only by its name: a spot with Android's "Re-up" purpose
    /// and no location (as a receipt's new shop is saved on Android).
    @discardableResult
    func saveShop(named name: String) throws -> String {
        defer { revision += 1 }
        let shop = SpotData(
            name: name, purposes: [.builtin(slug: "re_up")], latE7: nil, lonE7: nil,
            accuracyM: nil, radiusM: nil, purchasePrompts: false
        )
        return try journal.saveSpot(id: nil, spot: shop, nowMs: now)
    }

    func delete(_ id: String) throws {
        defer { revision += 1 }
        _ = try journal.deleteRecord(id: id)
    }

    /// "What I track": the data points the user has hidden, and the strain
    /// detail step.
    func tracking() -> Tracking {
        Tracking(
            hidden: Set((try? journal.hiddenDataPoints()) ?? []),
            strainDetail: StrainDetail.of((try? journal.strainDetail()) ?? StrainDetail.terpenes.rawValue)
        )
    }

    /// Shows or hides a data point; hiding keeps its values. The choice syncs.
    func setTracked(_ point: DataPoint, _ tracked: Bool) throws {
        defer { revision += 1 }
        try journal.setDataPointTracked(dataPoint: point.rawValue, tracked: tracked, nowMs: now)
    }

    /// Sets the strain detail step; lower steps hide fields, never delete them.
    func setStrainDetail(_ step: StrainDetail) throws {
        defer { revision += 1 }
        try journal.setStrainDetail(step: step.rawValue, nowMs: now)
    }

    /// Deletes a data point's values from every record; returns how many
    /// records changed.
    @discardableResult
    func deleteDataPoint(_ point: DataPoint) throws -> UInt32 {
        defer { revision += 1 }
        return try journal.deleteDataPoint(dataPoint: point.rawValue, nowMs: now)
    }

    /// Deletes every session's targeted symptoms and the user's own symptom
    /// tags (the Privacy Center's "Delete" when turning symptoms off).
    @discardableResult
    func deleteSymptoms() throws -> UInt32 {
        defer { revision += 1 }
        return try journal.deleteSymptoms(nowMs: now)
    }

    /// The method usually used for a product of this form (the core's rule).
    func usualMethod(form: String?) -> String? {
        try? journal.usualMethod(form: form, subtype: nil)
    }
}

extension StrainData {
    /// A strain known only by its name.
    static func named(_ name: String) -> StrainData {
        StrainData(name: name, lineage: nil, terpenes: [], strainType: nil, terpeneLevels: [], parents: [], cannabinoids: [])
    }
}
