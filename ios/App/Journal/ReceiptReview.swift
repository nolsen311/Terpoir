// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import UIKit
import TerpoirCore

/// One line of a receipt being reviewed.
struct ReviewLine: Identifiable {
    let id = UUID()
    /// The text as printed, wrapped rows joined: what's learned on Save.
    var text: String
    var name: String
    var quantity: UInt32
    var priceMinor: Int64?
    var rows: [UInt32]
    var included = true
    /// The linked product; nil when not linked yet.
    var product: String?
    /// Linked on its own, from a name learned earlier ("matched").
    var matched = false
    /// A new product, made on Save with this name.
    var newProduct = false
    var suggestions: [ScanSuggestion] = []
    /// The package bought, from the line's text: amount, pack, each or in all.
    var size: PackageSizeData?
}

/// A line's package from the core's breakdown of its text, with whether the
/// amount is each piece's or the pack's (`package_amount_per`).
func lineSize(_ breakdown: ItemBreakdownData) -> PackageSizeData? {
    guard breakdown.sizeMilli != nil || breakdown.pack != nil else { return nil }
    var size = PackageSizeData(
        milli: breakdown.sizeMilli, unit: breakdown.sizeMilli == nil ? nil : breakdown.sizeUnit, pack: breakdown.pack, per: nil
    )
    size.per = packageAmountPer(size: size, form: breakdown.form)
    return size
}

/// "3.5 g", "5 × 0.5 g", "5 × 0.5 g in all", "5-pack".
func sizeText(_ size: PackageSizeData) -> String {
    let amount = size.milli.map { "\(milliText($0)) \(size.unit ?? "")".trimmingCharacters(in: .whitespaces) }
    switch (size.pack, amount) {
    case let (pack?, amount?) where pack > 1:
        return size.per == "total" ? "\(pack)-pack, \(amount) in all" : "\(pack) × \(amount)"
    case let (pack?, nil):
        return "\(pack)-pack"
    case let (_, amount?):
        return amount
    default:
        return ""
    }
}

/// How the receipt's shop stands: recognised, guessed, or unknown.
enum ReviewShop: Equatable {
    case none
    case recognised(String)
    case guessed(String)
    case confirmed(String)
    case new(String)

    var spot: String? {
        switch self {
        case let .recognised(id), let .guessed(id), let .confirmed(id): return id
        case .none, .new: return nil
        }
    }

    /// Whether Save keeps the receipt's numbers with the shop: only when
    /// the user said which shop it is.
    var confirmedByUser: Bool {
        switch self {
        case .confirmed, .new: return true
        default: return false
        }
    }
}

/// The lines to review from the core's reading of a receipt: linked to
/// a product learned for that exact text, or offered suggestions.
@MainActor
func reviewLines(_ scan: ReceiptRowsScan, rows: [TextRowData], repo: JournalRepository, spot: String?) -> [ReviewLine] {
    scan.items.map { item in
        let text = item.rows.compactMap { Int($0) < rows.count ? rows[Int($0)].text : nil }.joined(separator: " ")
        var line = ReviewLine(
            text: text.isEmpty ? item.name : text, name: item.name, quantity: item.quantity,
            priceMinor: item.priceMinor, rows: item.rows
        )
        line.size = lineSize(item.breakdown)
        suggest(&line, repo: repo, spot: spot)
        return line
    }
}

@MainActor
private func suggest(_ line: inout ReviewLine, repo: JournalRepository, spot: String?) {
    let found = repo.suggestForReceiptItem(line.text, spot: spot).filter { $0.recordType == "product" }
    if let exact = found.first(where: { $0.matchKind == "exact" }) {
        line.product = exact.id
        line.matched = true
    }
    // The best and any as good: "Looks like …?", at most three.
    if let best = found.first {
        line.suggestions = Array(found.filter { $0.id == best.id || $0.close }.prefix(3))
    }
}

/// The receipt review (docs/design-decisions.md, "Rapid product entry"),
/// as on Android: the shop first, then every line with a checkbox and its
/// match on the shelf, and one purchase saved with a line per product.
/// Nothing changes in the journal until Save.
struct ReceiptReview: View {
    @ObservedObject var repo: JournalRepository
    let read: PhotoRead
    /// The first photo, in memory only, for the boxes on its rows.
    var photo: UIImage?
    let onDone: () -> Void

    /// The receipt's rows: the first photo's, or both photos' once joined.
    @State private var rows: [TextRowData] = []
    @State private var showingPhoto = false
    @State private var pickingShop = false
    @State private var cutOff = false
    @State private var shootingRest = false
    @State private var joining = false
    @State private var joinProblem: String?

    @State private var started = false
    @State private var scan: ReceiptRowsScan?
    @State private var lines: [ReviewLine] = []
    @State private var shop = ReviewShop.none
    @State private var shopName = ""
    @State private var newShop = ""
    @State private var choosingShop = false
    @State private var when = Date()
    @State private var currency = localCurrency
    @State private var missing = false
    @State private var error: String?

    var body: some View {
        let tracking = repo.tracking()
        let products = repo.products().filter { !$0.data.archived }
        let names = CatalogNames(repo)
        Form {
            if tracking.shows(.priceAndShop) { shopSection }
            Section {
                DatePicker("Date", selection: $when, displayedComponents: .date)
                if tracking.shows(.priceAndShop), let total = scan?.totalMinor {
                    Text("Total printed: \(formatPrice(total, currencyCode: currency))").foregroundStyle(.secondary)
                }
            }
            Section {
                if lines.isEmpty {
                    Text("No items were found. Add the lines you bought below, or try another photo.")
                }
                ForEach($lines) { $line in
                    lineRow($line, products: products, names: names, prices: tracking.shows(.priceAndShop))
                }
            } header: {
                Text("What you bought")
            } footer: {
                Text("Untick anything that isn't a product. Each ticked line needs a product from your shelf or a new one.")
            }
            Section {
                if cutOff {
                    Text("The receipt seems to run off the bottom of the photo.").font(.footnote)
                    Button("Add a photo of the rest") { shootingRest = true }
                        .disabled(joining || !CameraCapture.available)
                }
                if joining { Text("Joining the photos…").font(.footnote) }
                if let joinProblem { Text(joinProblem).font(.footnote).foregroundStyle(.red) }
                if photo != nil {
                    Button("Show the receipt") { showingPhoto = true }
                }
                Button("Missing a line?") { missing = true }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Receipt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
        }
        .sheet(isPresented: $missing) {
            NavigationStack { missingLines }
        }
        .sheet(isPresented: $showingPhoto) {
            NavigationStack { photoView }
        }
        .fullScreenCover(isPresented: $shootingRest) {
            CameraCapture { second in
                shootingRest = false
                if let second { joinRest(second) }
            }
            .ignoresSafeArea()
        }
        .onAppear(perform: start)
    }

    // MARK: The shop

    @ViewBuilder private var shopSection: some View {
        let spots = repo.spots()
        let shopTitle = { (id: String) in spots.first { $0.id == id }?.data.name ?? "this shop" }
        Section("Shop") {
            switch shop {
            case let .recognised(id), let .confirmed(id):
                HStack {
                    Text("\(shopTitle(id)) ✓").font(.headline)
                    Spacer()
                    Button("Change") { choosingShop = true }.buttonStyle(.borderless)
                }
            case let .guessed(id):
                Text("\(shopTitle(id))?").font(.headline)
                HStack {
                    Button("Yes") { shop = .confirmed(id) }
                    Spacer()
                    Button("Change") { choosingShop = true }
                }
                .buttonStyle(.borderless)
            case let .new(name):
                HStack {
                    Text("New shop: \(name)").font(.headline)
                    Spacer()
                    Button("Change") { choosingShop = true }.buttonStyle(.borderless)
                }
            case .none:
                Text("Which shop is this?").font(.headline)
                Button("Choose a shop") { choosingShop = true }
            }
            if choosingShop {
                ForEach(spots, id: \.id) { spot in
                    Button(spot.data.name) {
                        shop = .confirmed(spot.id)
                        choosingShop = false
                    }
                }
                HStack {
                    TextField("New shop", text: $newShop).textInputAutocapitalization(.words)
                    Button("Add") {
                        let name = newShop.trimmingCharacters(in: .whitespaces)
                        guard !name.isEmpty else { return }
                        shop = .new(name)
                        choosingShop = false
                    }
                    .buttonStyle(.borderless)
                }
                Button("No shop") {
                    shop = .none
                    choosingShop = false
                }
            }
        }
        .onChange(of: shop) { _, _ in refreshSuggestions() }
    }

    // MARK: A line

    private func lineRow(_ line: Binding<ReviewLine>, products: [Entry<ProductData>], names: CatalogNames, prices: Bool) -> some View {
        let value = line.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Button {
                    line.wrappedValue.included.toggle()
                } label: {
                    Image(systemName: value.included ? "checkmark.square.fill" : "square")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(value.included ? "Included" : "Left out")
                VStack(alignment: .leading) {
                    Text(value.text).font(.subheadline.monospaced())
                    if value.quantity > 1 { Text("× \(value.quantity)").font(.caption) }
                    if let size = value.size, !sizeText(size).isEmpty {
                        Text(sizeText(size)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                // Wrapped names: join with the next line, or split back.
                Menu {
                    if value.id != lines.last?.id {
                        Button("Join with next line") { joinWithNext(value.id) }
                    }
                    if value.rows.count > 1 {
                        Button("Split here") { split(value.id) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Line options")
                .disabled(value.id == lines.last?.id && value.rows.count < 2)
                Spacer()
                if prices, let price = value.priceMinor {
                    Text(formatPrice(price, currencyCode: currency)).font(.subheadline)
                }
            }
            if value.included {
                if let product = value.product, let data = products.first(where: { $0.id == product })?.data {
                    HStack {
                        Text(display(data, names)).font(.footnote.weight(.semibold))
                        if value.matched {
                            Text("matched").font(.caption2).padding(.horizontal, 6).background(.green.opacity(0.2), in: Capsule())
                        }
                        Spacer()
                        Button("Change") {
                            line.wrappedValue.product = nil
                            line.wrappedValue.matched = false
                        }
                        .buttonStyle(.borderless).font(.footnote)
                    }
                } else if value.newProduct {
                    HStack {
                        Text("New product: \(value.name)").font(.footnote.weight(.semibold))
                        Spacer()
                        Button("Change") { line.wrappedValue.newProduct = false }.buttonStyle(.borderless).font(.footnote)
                    }
                } else {
                    ForEach(value.suggestions, id: \.id) { suggestion in
                        Button("Looks like \(suggestion.name)?") { line.wrappedValue.product = suggestion.id }
                            .buttonStyle(.borderless).font(.footnote)
                    }
                    HStack {
                        Menu("Pick from your shelf") {
                            ForEach(products, id: \.id) { entry in
                                Button(display(entry.data, names)) { line.wrappedValue.product = entry.id }
                            }
                        }
                        Spacer()
                        Button("New product") { line.wrappedValue.newProduct = true }
                    }
                    .buttonStyle(.borderless).font(.footnote)
                }
            }
        }
        .opacity(value.included ? 1 : 0.5)
    }

    private func display(_ product: ProductData, _ names: CatalogNames) -> String {
        let title = names.title(product)
        return [title.brand, title.title].filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: Missing lines

    /// Rows no line came from, to add one by tapping it.
    private var missingLines: some View {
        let used = Set(lines.flatMap(\.rows))
        let unused = Array(rows.enumerated()).filter { !used.contains(UInt32($0.offset)) }
        return List(unused, id: \.offset) { pair in
            let index = pair.offset
            let row = pair.element
            Button(row.text) {
                addLine(row: index)
                missing = false
            }
            .foregroundStyle(.primary)
            .font(.subheadline.monospaced())
        }
        .navigationTitle("Tap a missing line")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { missing = false } } }
    }

    /// Adds a line the user picked from a row; nothing in it is filtered.
    private func addLine(row index: Int) {
        guard index < rows.count else { return }
        let text = rows[index].text
        let parsed = parseReceiptLine(line: text)
        var line = ReviewLine(text: text, name: parsed.name, quantity: parsed.quantity, priceMinor: parsed.priceMinor, rows: [UInt32(index)])
        line.size = lineSize(describeReceiptItem(text: text))
        suggest(&line, repo: repo, spot: shop.spot)
        lines.append(line)
    }

    // MARK: Wrapped lines

    /// "Join with next line" and "Split here": the lines' rows regrouped and
    /// read again by the core (`parse_receipt_row_groups`). A line keeps its
    /// tick and product when its first row still starts a line.
    private func regroup(_ groups: [[UInt32]]) {
        let before = Dictionary(lines.compactMap { line in line.rows.first.map { ($0, line) } }, uniquingKeysWith: { a, _ in a })
        let scanned = parseReceiptRowGroups(rows: rows, groups: groups)
        lines = reviewLines(scanned, rows: rows, repo: repo, spot: shop.spot).map { line in
            guard let first = line.rows.first, let old = before[first], old.rows == line.rows else { return line }
            var kept = line
            kept.included = old.included
            if old.product != nil || old.newProduct {
                kept.product = old.product
                kept.matched = old.matched
                kept.newProduct = old.newProduct
            }
            return kept
        }
    }

    private func joinWithNext(_ id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }), index + 1 < lines.count else { return }
        var groups = lines.map(\.rows)
        groups[index] += groups.remove(at: index + 1)
        regroup(groups)
    }

    private func split(_ id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }), lines[index].rows.count > 1 else { return }
        var groups = lines.map(\.rows)
        let parts = groups.remove(at: index).map { [$0] }
        groups.insert(contentsOf: parts, at: index)
        regroup(groups)
    }

    // MARK: The photo

    /// The receipt with a box on each row: tap one to add it as a line, or,
    /// picking the shop, to name the shop from it.
    private var photoView: some View {
        let used = Set(lines.flatMap(\.rows))
        return VStack(spacing: 8) {
            Picker("Tapping a row", selection: $pickingShop) {
                Text("Adds a missing line").tag(false)
                Text("Names the shop").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            if let photo, read.width > 0, read.height > 0 {
                GeometryReader { geo in
                    let scale = min(geo.size.width / CGFloat(read.width), geo.size.height / CGFloat(read.height))
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: photo)
                            .resizable()
                            .frame(width: CGFloat(read.width) * scale, height: CGFloat(read.height) * scale)
                        ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                            let row = pair.element
                            // Rows from a second photo lie below the first.
                            if row.bottom <= read.height {
                                Rectangle()
                                    .stroke(used.contains(UInt32(pair.offset)) ? Color.green : Color.orange, lineWidth: 2)
                                    .contentShape(Rectangle())
                                    .frame(width: CGFloat(row.right - row.left) * scale, height: CGFloat(row.bottom - row.top) * scale)
                                    .offset(x: CGFloat(row.left) * scale, y: CGFloat(row.top) * scale)
                                    .onTapGesture { tapRow(pair.offset, used: used) }
                                    .accessibilityLabel(row.text)
                                    .accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                }
            }
            Text("Green rows are lines already; orange ones aren't.").font(.footnote).foregroundStyle(.secondary)
        }
        .navigationTitle("The receipt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingPhoto = false } } }
    }

    private func tapRow(_ index: Int, used: Set<UInt32>) {
        if pickingShop {
            let name = rows[index].text.trimmingCharacters(in: .whitespaces)
            if let spot = repo.spots().first(where: { $0.data.name.caseInsensitiveCompare(name) == .orderedSame })?.id {
                shop = .confirmed(spot)
            } else if !name.isEmpty {
                shop = .new(name)
            }
            showingPhoto = false
        } else if !used.contains(UInt32(index)) {
            addLine(row: index)
        }
    }

    // MARK: A long receipt's second photo

    private func joinRest(_ second: UIImage) {
        joining = true
        joinProblem = nil
        Task {
            let rest = await PhotoReader.read(second)
            joining = false
            guard let joined = joinReceiptPhotos(first: rows, second: rest.rows) else {
                joinProblem = "Those photos don't overlap. Take the second so it shows the last few lines of the first again."
                return
            }
            rows = joined.rows
            cutOff = false
            let scanned = parseReceiptRows(rows: rows)
            scan = scanned
            // Lines the user already ticked or linked keep that.
            let before = Dictionary(lines.map { ($0.text, $0) }, uniquingKeysWith: { a, _ in a })
            lines = reviewLines(scanned, rows: rows, repo: repo, spot: shop.spot).map { line in
                guard let old = before[line.text] else { return line }
                var kept = line
                kept.included = old.included
                if old.product != nil || old.newProduct {
                    kept.product = old.product
                    kept.matched = old.matched
                    kept.newProduct = old.newProduct
                }
                return kept
            }
        }
    }

    // MARK: Reading and saving

    private func start() {
        guard !started else { return }
        started = true
        rows = read.rows
        if read.width > 0, read.height > 0 {
            cutOff = receiptCutOff(rows: rows, width: read.width, height: read.height).bottom
        }
        let scanned = parseReceiptRows(rows: rows)
        scan = scanned
        if let day = scanned.dateDay {
            when = Date(timeIntervalSince1970: Double(day) * 86_400 + 12 * 3_600)
        }
        if let found = repo.matchReceiptShop(rows: rows.map(\.text)) {
            if let spot = found.spot {
                shop = found.strong ? .recognised(spot) : .guessed(spot)
            }
            shopName = found.shop ?? scanned.shop ?? ""
        } else {
            shopName = scanned.shop ?? ""
        }
        if shop == .none, !shopName.isEmpty { newShop = shopName }
        lines = reviewLines(scanned, rows: rows, repo: repo, spot: shop.spot)
    }

    /// Suggestions follow the shop: what's bought there ranks higher.
    private func refreshSuggestions() {
        for index in lines.indices where lines[index].product == nil && !lines[index].newProduct {
            suggest(&lines[index], repo: repo, spot: shop.spot)
        }
    }

    private func save() {
        let kept = lines.filter(\.included)
        guard !kept.isEmpty else {
            error = "Tick at least one line, or cancel."
            return
        }
        guard kept.allSatisfy({ $0.product != nil || $0.newProduct }) else {
            error = "Each ticked line needs a product: pick one, or make a new one."
            return
        }
        let pricesAndShops = repo.tracking().shows(.priceAndShop)
        do {
            var spot = pricesAndShops ? shop.spot : nil
            if pricesAndShops, case let .new(name) = shop {
                spot = try repo.saveShop(named: name)
            }
            var purchaseLines: [PurchaseLineData] = []
            var learned: [(product: String, text: String)] = []
            for line in kept {
                var product = line.product
                if product == nil {
                    product = try repo.saveProduct(id: nil, ProductData(
                        name: line.name, form: nil, brand: nil, strains: [], thcMilli: nil, thcUnit: nil, cbdMilli: nil,
                        cbdUnit: nil, terpenes: [], batch: nil, packageDateDay: nil, identifiers: [], shops: spot.map { [$0] } ?? []
                    ))
                }
                guard let product else { continue }
                let price = pricesAndShops ? line.priceMinor : nil
                purchaseLines.append(PurchaseLineData(
                    lineId: nil, product: product, batch: nil,
                    priceMinorUnits: price, priceCurrency: price == nil ? nil : currency,
                    size: line.size, quantity: max(line.quantity, 1)
                ))
                learned.append((product, line.text))
            }
            // Noon that day, as Android dates receipts.
            let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: when) ?? when
            let time = LocalTimeData(
                unixMs: Int64(noon.timeIntervalSince1970 * 1000),
                utcOffsetMin: Int16(TimeZone.current.secondsFromGMT(for: noon) / 60)
            )
            try repo.savePurchase(id: nil, PurchaseData(when: time, spot: spot, lines: purchaseLines))
            // What the user confirmed teaches the journal; a refused name
            // doesn't stop the save.
            if let spot, shop.confirmedByUser {
                try? repo.rememberReceiptShop(spot: spot, rows: rows.map(\.text))
            }
            for (product, text) in learned {
                try? repo.learnReceiptName(product: product, line: text)
            }
            onDone()
        } catch {
            self.error = "The purchase couldn't be saved. Try again."
        }
    }
}

/// A receipt from the camera to its review, for New product's Receipt and
/// a tapped "Quick log?".
struct ReceiptScanFlow: View {
    @ObservedObject var repo: JournalRepository
    let onDone: () -> Void
    @State private var read: PhotoRead?
    @State private var photo: UIImage?
    @State private var reading = false
    @State private var shooting = true

    var body: some View {
        Group {
            if let read {
                NavigationStack { ReceiptReview(repo: repo, read: read, photo: photo, onDone: onDone) }
            } else if reading {
                ProgressView("Reading the receipt…")
            } else if !CameraCapture.available {
                VStack(spacing: 12) {
                    Text("Scanning a receipt needs a camera.")
                    Button("Close", action: onDone)
                }
            } else {
                Color.clear
            }
        }
        .fullScreenCover(isPresented: $shooting) {
            CameraCapture { photo in
                shooting = false
                guard let photo else {
                    onDone()
                    return
                }
                reading = true
                Task {
                    self.photo = photo
                    read = await PhotoReader.read(photo)
                    reading = false
                }
            }
            .ignoresSafeArea()
        }
        .onAppear { if !CameraCapture.available { shooting = false } }
    }
}
