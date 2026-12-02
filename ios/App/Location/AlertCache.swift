// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import Foundation
import TerpoirCore

/// How much a "Notify me" alert says (docs/design-decisions.md, "Geofence
/// alerts and notification tiers").
enum AlertTier: Int, Comparable {
    /// "Did you hit a spot?": never which spot. The default.
    case discreet
    /// "You're at …": the spot's name.
    case named
    /// The name, the average rating, the sessions there and the last product.
    case rich

    static func < (a: AlertTier, b: AlertTier) -> Bool { a.rawValue < b.rawValue }

    /// From the two toggles: details include the name.
    static func from(names: Bool, details: Bool) -> AlertTier {
        details ? .rich : names ? .named : .discreet
    }
}

/// What an alert may show about one watched spot, kept only as far as the
/// tier allows.
struct CachedSpot: Codable, Equatable {
    var name: String
    var sessions: UInt32?
    var ratingTenths: UInt32?
    var lastProduct: String?

    init(_ alert: SpotAlert, tier: AlertTier) {
        name = alert.name
        if tier == .rich {
            sessions = alert.sessions
            ratingTenths = alert.averageRatingTenths
            lastProduct = alert.lastProduct
        }
    }

    init(name: String, sessions: UInt32? = nil, ratingTenths: UInt32? = nil, lastProduct: String? = nil) {
        self.name = name
        self.sessions = sessions
        self.ratingTenths = ratingTenths
        self.lastProduct = lastProduct
    }

    /// Only the name, for the Named tier.
    var namedOnly: CachedSpot { CachedSpot(name: name) }
}

/// The small notification cache outside the encrypted journal, so a Named
/// or Rich alert can say something while the journal is locked: by opaque
/// region ID ("s0"…), never a record ID. In Application Support, excluded
/// from backups, readable after the phone's first unlock. Only kept while a
/// tier above discreet is on; deleted when "Notify me" goes off.
struct AlertCache {
    let url: URL

    static let shared = AlertCache(url: URL.applicationSupportDirectory.appending(path: "alerts/spots.json"))

    func read() -> [String: CachedSpot] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: CachedSpot].self, from: data)) ?? [:]
    }

    func write(_ spots: [String: CachedSpot]) {
        guard !spots.isEmpty else {
            delete()
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(spots)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var file = url
            try file.setResourceValues(values)
        } catch {
            delete()
        }
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
    }

    /// After a tier went down: keeps what the lower tier shows, or nothing.
    func narrow(to tier: AlertTier) {
        switch tier {
        case .discreet: delete()
        case .named: write(read().mapValues(\.namedOnly))
        case .rich: break
        }
    }
}

/// An alert's title and text at a tier, from its cache entry; discreet
/// without one.
func alertText(_ spot: CachedSpot?, tier: AlertTier) -> (title: String, body: String) {
    let discreet = (title: "Did you hit a spot?", body: "Tap to see where.")
    guard tier > .discreet, let spot, !spot.name.isEmpty else { return discreet }
    var details: [String] = []
    if tier == .rich {
        if let rating = spot.ratingTenths { details.append(String(format: "%.1f★", Double(rating) / 10)) }
        if let sessions = spot.sessions, sessions > 0 { details.append(sessions == 1 ? "1 session" : "\(sessions) sessions") }
        if let product = spot.lastProduct { details.append("last: \(product)") }
    }
    return (title: "You're at \(spot.name)", body: details.isEmpty ? discreet.body : details.joined(separator: " · "))
}
