// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

/// Potency units, as the core stores them.
let potencyUnits = ["percent", "mg_per_unit", "mg_total"]

/// A product: its name (optional, as on Android), type, brand, strains and
/// what its label says (potency, terpenes, batch, package date, codes),
/// each hidden with its data point in "What I track". A new product can
/// be filled from a label photo, read on the phone. Fields it doesn't
/// show (sizes, other cannabinoids...) are kept as they are.
struct ProductEditor: View {
    @ObservedObject var repo: JournalRepository
    let id: String?
    @Environment(\.dismiss) private var dismiss

    @State private var loaded: ProductData?
    @State private var started = false
    @State private var name = ""
    @State private var form = ""
    @State private var brand = ""
    @State private var strains = ""
    @State private var thc = ""
    @State private var thcUnit = "percent"
    @State private var cbd = ""
    @State private var cbdUnit = "percent"
    @State private var terpenes: [TagIntensity] = []
    @State private var batch = ""
    @State private var packageDay: Int64?
    @State private var identifiers: [IdentifierData] = []
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var loggingPurchase = false
    @State private var scanningLabel = false
    @State private var scanningReceipt = false
    @State private var sharing = false
    @State private var reading = false
    @State private var scanNote: String?
    @State private var catalogStrains: [CatalogStrainData] = []
    @State private var knownCode: String?
    @State private var lookalike: (data: ProductData, name: String)?

    var body: some View {
        // Hidden fields keep what was loaded, so they're saved as they were.
        let tracking = repo.tracking()
        Form {
            if reading { Text("Reading the label…").font(.footnote) }
            if let scanNote { Text(scanNote).font(.footnote) }
            TextField("Name (optional)", text: $name)
            Picker("Type", selection: $form) {
                Text("None").tag("")
                ForEach(vocabulary().forms, id: \.self) { Text(label($0)).tag($0) }
            }
            if tracking.shows(.brand) {
                TextField("Brand", text: $brand)
                    .textInputAutocapitalization(.words)
            }
            if tracking.shows(.strain) {
                TextField("Strains, separated by commas", text: $strains)
                    .textInputAutocapitalization(.words)
                // Catalog strains the label names, offered, never added untapped.
                ForEach(catalogStrains, id: \.name) { strain in
                    Button("Add \(strain.name)") { addStrain(strain.name) }
                }
            }
            if tracking.shows(.potency) {
                Section("Potency") {
                    potencyRow("THC", value: $thc, unit: $thcUnit)
                    potencyRow("CBD", value: $cbd, unit: $cbdUnit)
                }
            }
            if tracking.shows(.terpenes), !terpenes.isEmpty {
                Section("Terpenes") {
                    ForEach(terpenes, id: \.tag) { terpene in
                        HStack {
                            Text(tagLabel(terpene.tag, [:]))
                            Spacer()
                            Text("\(milliText(terpene.value))%").foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { terpenes.remove(atOffsets: $0) }
                }
            }
            if tracking.shows(.batch) {
                Section("Batch") {
                    TextField("Batch or lot", text: $batch)
                        .autocorrectionDisabled()
                    if let day = packageDay {
                        DatePicker("Package date", selection: Binding(
                            get: { Date(timeIntervalSince1970: Double(day) * 86_400) },
                            set: { packageDay = Int64(($0.timeIntervalSince1970 / 86_400).rounded(.down)) }
                        ), displayedComponents: .date)
                        Button("Remove package date", role: .destructive) { packageDay = nil }
                    } else {
                        Button("Add package date") { packageDay = Int64((Date().timeIntervalSince1970 / 86_400).rounded(.down)) }
                    }
                }
            }
            if !identifiers.isEmpty {
                Section("Scanned codes") {
                    ForEach(identifiers, id: \.code) { code in
                        VStack(alignment: .leading) {
                            Text(code.code).font(.footnote.monospaced()).textSelection(.enabled)
                            Text(label(code.kind)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { identifiers.remove(atOffsets: $0) }
                }
            }
            // Names learned from receipts, each forgotten at once.
            if let id, let learned = loaded?.receiptNames, !learned.isEmpty {
                Section("Seen on receipts as") {
                    ForEach(learned, id: \.self) { text in
                        HStack {
                            Text(text).font(.footnote.monospaced())
                            Spacer()
                            Button("Forget", role: .destructive) { forget(text, product: id) }
                                .buttonStyle(.borderless).font(.footnote)
                                .accessibilityLabel("Forget \(text)")
                        }
                    }
                }
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
            if let id, tracking.shows(.purchases) {
                let shops = Dictionary(uniqueKeysWithValues: repo.spots().map { ($0.id, $0.data.name) })
                Section("Purchases") {
                    ForEach(repo.purchases(of: id), id: \.id) { purchase in
                        Text(purchaseLine(purchase.data, product: id, shops: shops, pricesAndShops: tracking.shows(.priceAndShop)))
                    }
                    Button("Log a purchase") { loggingPurchase = true }
                }
            }
            if id != nil {
                Button("Delete product", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(id == nil ? "New product" : "Product")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if id == nil, CameraCapture.available {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Label") { scanningLabel = true }
                        if tracking.shows(.purchases) {
                            Button("Receipt") { scanningReceipt = true }
                        }
                    } label: {
                        Image(systemName: "camera")
                    }
                    .accessibilityLabel("Scan")
                    .disabled(reading)
                }
            }
            if id != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share")
                }
            }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(reading) }
        }
        // Shares what's saved, not unsaved edits.
        .sheet(isPresented: $sharing) {
            if let id, let product = repo.product(id) {
                let strainNames = Dictionary(uniqueKeysWithValues: repo.strains().map { ($0.id, $0.data.name) })
                let terpeneNames = Dictionary(uniqueKeysWithValues: repo.tags(category: "terpene").map { ($0.id, $0.data.name) })
                NavigationStack {
                    ShareEntryView(options: productShareOptions(tracking: tracking)) { chosen, _, mark in
                        productShare(
                            product, title: displayName(product), strains: product.strains.compactMap { strainNames[$0] },
                            terpeneNames: terpeneNames, chosen: chosen, mark: mark
                        )
                    }
                }
            }
        }
        .confirmationDialog("Delete this product?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let id { try? repo.delete(id) }
                dismiss()
            }
        }
        .alert("Already on your shelf", isPresented: Binding(get: { knownCode != nil }, set: { if !$0 { knownCode = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("That code is on \(knownCode ?? "another product"). You may want to log a purchase of that one instead.")
        }
        .alert("Same product?", isPresented: Binding(get: { lookalike != nil }, set: { if !$0 { lookalike = nil } })) {
            Button("Save as new") {
                if let data = lookalike?.data { write(data) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This looks like \(lookalike?.name ?? "a product you have"). Save it as a new product anyway?")
        }
        .sheet(isPresented: $loggingPurchase) {
            if let id {
                NavigationStack { PurchaseEditor(repo: repo, product: id) }
            }
        }
        // A receipt saves its products and purchase itself, then closes
        // New product too.
        .fullScreenCover(isPresented: $scanningReceipt) {
            ReceiptScanFlow(repo: repo) {
                scanningReceipt = false
                dismiss()
            }
        }
        .fullScreenCover(isPresented: $scanningLabel) {
            CameraCapture { photo in
                scanningLabel = false
                if let photo { readLabel(photo, tracking: tracking) }
            }
            .ignoresSafeArea()
        }
        .onAppear(perform: load)
    }

    private func potencyRow(_ title: String, value: Binding<String>, unit: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField("Amount", text: value)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
            Picker(title, selection: unit) {
                ForEach(potencyUnits, id: \.self) { Text(label($0)).tag($0) }
            }
            .labelsHidden()
        }
    }

    private func load() {
        guard !started else { return }
        started = true
        guard let id, let product = repo.product(id) else { return }
        loaded = product
        name = product.name
        form = product.form ?? ""
        brand = product.brand.flatMap { brandId in repo.brands().first { $0.id == brandId }?.data.name } ?? ""
        let strainNames = Dictionary(uniqueKeysWithValues: repo.strains().map { ($0.id, $0.data.name) })
        strains = product.strains.compactMap { strainNames[$0] }.joined(separator: ", ")
        thc = product.thcMilli.map(milliText) ?? ""
        thcUnit = product.thcUnit ?? "percent"
        cbd = product.cbdMilli.map(milliText) ?? ""
        cbdUnit = product.cbdUnit ?? "percent"
        terpenes = product.terpenes
        batch = product.batch ?? ""
        packageDay = product.packageDateDay
        identifiers = product.identifiers
    }

    private func forget(_ text: String, product: String) {
        do {
            try repo.forgetReceiptName(product: product, line: text)
            loaded?.receiptNames.removeAll { $0 == text }
        } catch {
            self.error = "That name couldn't be forgotten. Try again."
        }
    }

    private func addStrain(_ strainName: String) {
        let names = strains.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !names.contains(where: { $0.caseInsensitiveCompare(strainName) == .orderedSame }) {
            strains = (names + [strainName]).joined(separator: ", ")
        }
        catalogStrains.removeAll { $0.name == strainName }
    }

    /// Fills the editor from a label photo, as Android does: only what's
    /// tracked, codes always, and an empty Brand and Strains from names the
    /// label gives in full.
    private func readLabel(_ photo: UIImage, tracking: Tracking) {
        reading = true
        scanNote = nil
        Task {
            let read = await PhotoReader.read(photo)
            for code in read.codes { addCode(code.code, kind: code.kind) }
            let text = read.text
            guard !text.isEmpty else {
                scanNote = read.codes.isEmpty ? "No text was found on that photo. Try again closer, in good light." : nil
                reading = false
                return
            }
            let found = parseLabel(text: text)
            if tracking.shows(.potency) {
                if let milli = found.thcMilli { thc = milliText(milli) }
                if let unit = found.thcUnit { thcUnit = unit }
                if let milli = found.cbdMilli { cbd = milliText(milli) }
                if let unit = found.cbdUnit { cbdUnit = unit }
            }
            if tracking.shows(.batch) {
                if let lot = found.batch { batch = lot }
                if let day = found.packageDateDay { packageDay = day }
            }
            if tracking.shows(.terpenes), !found.terpenes.isEmpty { terpenes = found.terpenes }
            for tag in found.packageTags { addCode(tag, kind: "package_tag") }
            let named = repo.namesOnLabel(text)
            if tracking.shows(.brand), brand.trimmingCharacters(in: .whitespaces).isEmpty {
                let brands = named.filter { $0.recordType == "brand" }
                if brands.count == 1 { brand = brands[0].name }
            }
            if tracking.shows(.strain) {
                if strains.trimmingCharacters(in: .whitespaces).isEmpty {
                    strains = named.filter { $0.recordType == "strain" }.map(\.name).joined(separator: ", ")
                }
                catalogStrains = OfflineCatalog.findInLabel(text, exclude: repo.strains().map(\.data.name))
            }
            scanNote = "Filled in from the label. Check it before you save."
            reading = false
        }
    }

    /// Adds a scanned code; one already on another product is pointed out.
    private func addCode(_ code: String, kind: String) {
        if !identifiers.contains(where: { $0.code == code }) {
            identifiers.append(IdentifierData(code: code, kind: kind))
        }
        if let match = repo.findProducts(name: nil, brand: nil, codes: [code]).first(where: { $0.id != id }),
           let other = repo.product(match.id) {
            knownCode = displayName(other)
        }
    }

    private func displayName(_ product: ProductData) -> String {
        let title = CatalogNames(repo).title(product)
        return [title.brand, title.title].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func save() {
        let tracking = repo.tracking()
        let brandName = brand.trimmingCharacters(in: .whitespaces)
        let strainNames = strains.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // As on Android: a product needs a name, a strain, a brand or a type.
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty || !strainNames.isEmpty || !brandName.isEmpty || !form.isEmpty else {
            error = "Give it a name, a strain, a brand or a type."
            return
        }
        let thcInput = MilliInput(thc)
        let cbdInput = MilliInput(cbd)
        guard thcInput != .invalid, cbdInput != .invalid else {
            error = "THC and CBD need a number, such as 22.5."
            return
        }
        do {
            let brandId: String? = brandName.isEmpty ? nil
                : try repo.brands().first { $0.data.name.caseInsensitiveCompare(brandName) == .orderedSame }?.id
                    ?? repo.saveBrand(id: nil, BrandData(name: brandName))
            var product = loaded ?? ProductData(
                name: "", form: nil, brand: nil, strains: [], thcMilli: nil, thcUnit: nil, cbdMilli: nil, cbdUnit: nil,
                terpenes: [], batch: nil, packageDateDay: nil, identifiers: [], shops: []
            )
            product.name = name.trimmingCharacters(in: .whitespaces)
            product.form = form.isEmpty ? nil : form
            product.brand = brandId
            product.strains = try repo.strainIds(named: strainNames)
            if tracking.shows(.potency) {
                if case let .value(milli) = thcInput {
                    product.thcMilli = milli
                    product.thcUnit = thcUnit
                } else {
                    product.thcMilli = nil
                    product.thcUnit = nil
                }
                if case let .value(milli) = cbdInput {
                    product.cbdMilli = milli
                    product.cbdUnit = cbdUnit
                } else {
                    product.cbdMilli = nil
                    product.cbdUnit = nil
                }
            }
            if tracking.shows(.terpenes) { product.terpenes = terpenes }
            if tracking.shows(.batch) {
                let lot = batch.trimmingCharacters(in: .whitespaces)
                product.batch = lot.isEmpty ? nil : lot
                product.packageDateDay = packageDay
            }
            product.identifiers = identifiers
            // A new product that looks like one already saved is checked first.
            if id == nil, let match = repo.findProducts(name: product.name, brand: product.brand, codes: identifiers.map(\.code)).first,
               let other = repo.product(match.id) {
                lookalike = (product, displayName(other))
                return
            }
            write(product)
        } catch {
            self.error = "The product couldn't be saved. Try again."
        }
    }

    private func write(_ product: ProductData) {
        do {
            try repo.saveProduct(id: id, product)
            dismiss()
        } catch {
            self.error = "The product couldn't be saved. Try again."
        }
    }
}
