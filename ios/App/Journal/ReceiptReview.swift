// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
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
    let onDone: () -> Void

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
                }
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
        let rows = Array(read.rows.enumerated()).filter { !used.contains(UInt32($0.offset)) }
        return List(rows, id: \.offset) { pair in
            let index = pair.offset
            let row = pair.element
            Button(row.text) {
                let parsed = parseReceiptLine(line: row.text)
                var line = ReviewLine(text: row.text, name: parsed.name, quantity: parsed.quantity, priceMinor: parsed.priceMinor, rows: [UInt32(index)])
                suggest(&line, repo: repo, spot: shop.spot)
                lines.append(line)
                missing = false
            }
            .foregroundStyle(.primary)
            .font(.subheadline.monospaced())
        }
        .navigationTitle("Tap a missing line")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { missing = false } } }
    }

    // MARK: Reading and saving

    private func start() {
        guard !started else { return }
        started = true
        let scanned = parseReceiptRows(rows: read.rows)
        scan = scanned
        if let day = scanned.dateDay {
            when = Date(timeIntervalSince1970: Double(day) * 86_400 + 12 * 3_600)
        }
        if let found = repo.matchReceiptShop(rows: read.rows.map(\.text)) {
            if let spot = found.spot {
                shop = found.strong ? .recognised(spot) : .guessed(spot)
            }
            shopName = found.shop ?? scanned.shop ?? ""
        } else {
            shopName = scanned.shop ?? ""
        }
        if shop == .none, !shopName.isEmpty { newShop = shopName }
        lines = reviewLines(scanned, rows: read.rows, repo: repo, spot: shop.spot)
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
                    quantity: max(line.quantity, 1)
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
                try? repo.rememberReceiptShop(spot: spot, rows: read.rows.map(\.text))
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
    @State private var reading = false
    @State private var shooting = true

    var body: some View {
        Group {
            if let read {
                NavigationStack { ReceiptReview(repo: repo, read: read, onDone: onDone) }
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
                    read = await PhotoReader.read(photo)
                    reading = false
                }
            }
            .ignoresSafeArea()
        }
        .onAppear { if !CameraCapture.available { shooting = false } }
    }
}
