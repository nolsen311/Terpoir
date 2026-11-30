// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import Foundation
import TerpoirCore

/// The offline strain catalog bundled with the app, as on Android
/// (docs/design-decisions.md, "Offline strain catalog"): Kushy's open strain
/// list, factual columns only. The core reads and searches it on the phone;
/// nothing is sent anywhere. Loaded once, on first use.
@MainActor
enum OfflineCatalog {
    /// How many suggestions the strain editor shows.
    static let suggestions: UInt32 = 3

    private static var catalog: StrainCatalog?
    private static var tried = false

    /// Strains whose names match `query`, best first; empty if the catalog
    /// can't be read.
    static func search(_ query: String) -> [CatalogStrainData] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2, let catalog = load() else { return [] }
        return catalog.search(query: q, limit: suggestions)
    }

    /// Catalog strains a scanned label names in full that the journal
    /// lacks (`exclude`), longest first, at most three (as on Android).
    static func findInLabel(_ text: String, exclude: [String]) -> [CatalogStrainData] {
        load()?.findInLabel(text: text, exclude: exclude, limit: suggestions) ?? []
    }

    private static func load() -> StrainCatalog? {
        if !tried {
            tried = true
            if let url = Bundle.main.url(forResource: "strains-kushy", withExtension: "tsv"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                catalog = try? StrainCatalog.open(text: text)
            }
        }
        return catalog
    }
}

extension StrainFields {
    /// "Use" on a catalog strain: its spelling of the name, then only what is
    /// still empty: the type, and from the Terpenes step the breeder and the
    /// lineage notes (`A × B`); at the Detailed step its parents too, linked
    /// to the journal's strains by name (`existing`, the core's IDs, empty
    /// where there's none) or kept as names to create at Save.
    func using(_ strain: CatalogStrainData, step: StrainDetail, existing: [String]) -> StrainFields {
        var fields = self
        fields.name = strain.name
        if fields.type == nil { fields.type = strain.strainType }
        if step != .simple {
            if fields.breeder.trimmingCharacters(in: .whitespaces).isEmpty, let breeder = strain.breeder {
                fields.breeder = breeder
            }
            if fields.lineage.trimmingCharacters(in: .whitespaces).isEmpty, !strain.parents.isEmpty {
                fields.lineage = strain.parents.joined(separator: " × ")
            }
        }
        if step == .detailed {
            for (name, id) in zip(strain.parents, existing) {
                if id.isEmpty {
                    if !fields.newParents.contains(name) { fields.newParents.append(name) }
                } else if !fields.parents.contains(id) {
                    fields.parents.append(id)
                }
            }
        }
        return fields
    }
}
