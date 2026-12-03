// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import Foundation
import TerpoirCore
@testable import Terpoir

/// The journal the store screenshots show, as Android's `seedDemo`:
/// made-up brands and a shop, common strain names, and two weeks of
/// sessions ending now: six with the gummies, all rated 5, against seven
/// others, so Insights has a comparison.
@MainActor
func seedDemo(_ repo: JournalRepository, now: Date = Date()) throws {
    let offset = Int16(TimeZone.current.secondsFromGMT(for: now) / 60)
    let midnight = Calendar.current.startOfDay(for: now)
    func daysAgo(_ days: Int, _ hour: Int) -> LocalTimeData {
        let at = midnight.addingTimeInterval(Double(-days * 86_400 + hour * 3_600))
        return LocalTimeData(unixMs: Int64(at.timeIntervalSince1970 * 1000), utcOffsetMin: offset)
    }
    func tag(_ slug: String) -> TagRefData { .builtin(slug: slug) }

    let shop = try repo.saveSpot(id: nil, SpotData(
        name: "Greenleaf on Main", purposes: [tag("re_up")], latE7: nil, lonE7: nil,
        accuracyM: nil, radiusM: nil, purchasePrompts: false
    ))
    let meadow = try repo.saveBrand(id: nil, BrandData(name: "Meadow & Co."))
    let nightjar = try repo.saveBrand(id: nil, BrandData(name: "Nightjar Kitchen"))
    let coastal = try repo.saveBrand(id: nil, BrandData(name: "Coastal Extracts"))

    func strain(_ name: String, _ type: String, _ lineage: String, _ terpenes: [String]) throws -> String {
        try repo.saveStrain(id: nil, StrainData(
            name: name, lineage: lineage, terpenes: terpenes.map(tag), strainType: type,
            terpeneLevels: terpenes.enumerated().map { TerpeneLevelData(terpene: tag($1), level: $0 == 0 ? "dominant" : "secondary") },
            parents: [], cannabinoids: []
        ))
    }
    let blueDream = try strain("Blue Dream", "hybrid", "Blueberry x Haze", ["myrcene", "pinene"])
    let gdp = try strain("Granddaddy Purple", "indica", "Purple Urkle x Big Bud", ["myrcene", "caryophyllene"])
    let sourDiesel = try strain("Sour Diesel", "sativa", "Chemdawg x Super Skunk", ["caryophyllene", "limonene"])

    func product(_ name: String, _ form: String, _ brand: String, _ strains: [String], thc: Int64, thcUnit: String,
                 cbd: Int64? = nil, cbdUnit: String? = nil, terpenes: [TagIntensity] = []) throws -> String {
        try repo.saveProduct(id: nil, ProductData(
            name: name, form: form, brand: brand, strains: strains, thcMilli: thc, thcUnit: thcUnit,
            cbdMilli: cbd, cbdUnit: cbdUnit, terpenes: terpenes, batch: nil, packageDateDay: nil,
            identifiers: [], shops: [shop]
        ))
    }
    let flower = try product(
        "Blue Dream", "flower", meadow, [blueDream], thc: 22_400, thcUnit: "percent",
        terpenes: [TagIntensity(tag: tag("myrcene"), value: 1_150), TagIntensity(tag: tag("pinene"), value: 420)]
    )
    let gummies = try product(
        "Granddaddy Purple", "edible", nightjar, [gdp], thc: 5_000, thcUnit: "mg_per_unit", cbd: 1_000, cbdUnit: "mg_per_unit"
    )
    let cart = try product(
        "Sour Diesel", "vape_cart", coastal, [sourDiesel], thc: 84_000, thcUnit: "percent",
        terpenes: [TagIntensity(tag: tag("limonene"), value: 2_300)]
    )
    let tincture = try product(
        "Calm 1:1 Drops", "tincture", meadow, [], thc: 300_000, thcUnit: "mg_total", cbd: 300_000, cbdUnit: "mg_total"
    )

    _ = try repo.savePurchase(id: nil, PurchaseData(when: daysAgo(15, 17), spot: shop, lines: [
        PurchaseLineData(lineId: nil, product: flower, batch: nil, priceMinorUnits: 4_500, priceCurrency: "USD"),
        PurchaseLineData(lineId: nil, product: gummies, batch: nil, priceMinorUnits: 2_200, priceCurrency: "USD"),
        PurchaseLineData(lineId: nil, product: cart, batch: nil, priceMinorUnits: 3_800, priceCurrency: "USD"),
    ]))

    func session(
        _ when: LocalTimeData, _ product: String, _ method: String, _ dose: Int64, _ unit: String, _ intention: String,
        _ activity: String, _ effects: [String: Int64], rating: UInt8, moodBefore: UInt8, moodAfter: UInt8,
        onset: UInt32, duration: UInt32, symptom: (String, String)? = nil
    ) throws {
        _ = try repo.saveSession(id: nil, SessionData(
            when: when,
            lines: [ProductLineData(lineId: nil, product: product, method: method, doseMilli: dose, doseUnit: unit,
                                    purchaseId: nil, purchaseLineId: nil, shop: nil)],
            activity: activity, intention: intention, moodBefore: moodBefore, social: "solo",
            effects: effects.sorted { $0.key < $1.key }.map { TagIntensity(tag: tag($0.key), value: $0.value) },
            onsetMin: onset, peakMin: nil, durationMin: duration, moodAfter: moodAfter, rating: rating,
            wouldRepeat: rating >= 4, spot: nil,
            symptoms: symptom.map { [SymptomData(tag: tag($0.0), result: $0.1)] } ?? [],
            attachments: []
        ))
    }

    let sleep: [String: Int64] = ["sleepy": 4, "relaxed": 3]
    try session(daysAgo(14, 22), gummies, "edible", 5_000, "mg", "sleep", "reading in bed", sleep, rating: 5, moodBefore: 2, moodAfter: 4, onset: 50, duration: 420, symptom: ("sleep", "helped"))
    try session(daysAgo(12, 13), cart, "vape_cart", 2_000, "puffs", "create", "sketching", ["focused": 3, "creative": 4], rating: 4, moodBefore: 3, moodAfter: 4, onset: 5, duration: 120)
    try session(daysAgo(11, 22), gummies, "edible", 5_000, "mg", "sleep", "wind-down", sleep, rating: 5, moodBefore: 2, moodAfter: 4, onset: 55, duration: 400, symptom: ("sleep", "helped"))
    try session(daysAgo(9, 23), gummies, "edible", 5_000, "mg", "sleep", "reading in bed", sleep, rating: 5, moodBefore: 2, moodAfter: 4, onset: 50, duration: 420, symptom: ("sleep", "helped"))
    try session(daysAgo(10, 20), flower, "vaped_flower", 2_000, "hits", "relax", "movie night", ["relaxed": 4, "euphoric": 2, "hungry": 2], rating: 4, moodBefore: 3, moodAfter: 4, onset: 10, duration: 150)
    try session(daysAgo(8, 14), cart, "vape_cart", 2_000, "puffs", "create", "writing", ["focused": 4, "creative": 3], rating: 4, moodBefore: 3, moodAfter: 4, onset: 5, duration: 110)
    try session(daysAgo(7, 21), tincture, "tincture", 500, "ml", "relief", "after a long run", ["relaxed": 3], rating: 4, moodBefore: 2, moodAfter: 4, onset: 30, duration: 240, symptom: ("pain", "helped"))
    try session(daysAgo(6, 22), gummies, "edible", 5_000, "mg", "sleep", "reading in bed", sleep, rating: 5, moodBefore: 3, moodAfter: 5, onset: 45, duration: 420, symptom: ("sleep", "helped"))
    try session(daysAgo(5, 19), flower, "vaped_flower", 3_000, "hits", "relax", "cooking", ["relaxed": 3, "dry_mouth": 2, "anxious": 1], rating: 3, moodBefore: 3, moodAfter: 3, onset: 10, duration: 140)
    try session(daysAgo(4, 11), cart, "vape_cart", 3_000, "puffs", "create", "guitar practice", ["creative": 4, "euphoric": 3, "focused": 3], rating: 4, moodBefore: 3, moodAfter: 5, onset: 5, duration: 120)
    try session(daysAgo(3, 23), gummies, "edible", 5_000, "mg", "sleep", "wind-down", sleep, rating: 5, moodBefore: 3, moodAfter: 4, onset: 45, duration: 400, symptom: ("sleep", "helped"))
    try session(daysAgo(2, 22), gummies, "edible", 5_000, "mg", "sleep", "wind-down", ["sleepy": 5, "relaxed": 3], rating: 5, moodBefore: 2, moodAfter: 4, onset: 50, duration: 450, symptom: ("sleep", "helped"))
    try session(daysAgo(1, 20), flower, "vaped_flower", 2_000, "hits", "relax", "board games", ["relaxed": 4, "euphoric": 3], rating: 3, moodBefore: 3, moodAfter: 4, onset: 10, duration: 150)
    try session(daysAgo(0, 9), tincture, "tincture", 250, "ml", "relief", "before work", ["relaxed": 2, "focused": 2], rating: 4, moodBefore: 3, moodAfter: 4, onset: 25, duration: 200, symptom: ("anxiety", "helped"))
}
