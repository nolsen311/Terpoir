// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import CoreLocation
import Foundation
import TerpoirCore

/// "Address search" (docs/design-decisions.md, "Address search"): off by
/// default. Only the coordinates of a picked result are kept, with the
/// spot, so off has nothing to clean up; it stops every search.
enum AddressSearch {
    static let key = "privacy.address_search"

    static let toggle = PrivacyToggle(
        id: "address_search",
        title: "Address search",
        does: "Lets you set a spot's location by searching for an address or a business name, instead of using your phone's location. A search runs only when you tap Search, never while you type.",
        leaves: "What you type and your IP address go to OpenStreetMap search, and to Apple's address lookup. Your location is never sent, and nothing from your journal is. Only the coordinates of the result you pick are kept, inside your encrypted journal.",
        who: "komoot, the company that runs the OpenStreetMap search Terpoir uses (photon.komoot.io), and Apple see your searches and your IP address. Searching for a shop's name tells them you were looking for that shop.",
        undo: "Turn it off here. Terpoir stops sending searches. Locations you already picked stay with your spots; nothing else was kept.",
        defaultOn: false,
        onAction: {},
        offAction: {}
    )

    static var isOn: Bool { PrivacySettings().isOn(toggle) }
}

/// Photon's only way onto the network, as Android's `SearchGateway`: a
/// request is refused before any connection unless the toggle is on and it
/// goes over HTTPS to Photon. No redirects, cache or cookies.
enum SearchGateway {
    /// Photon, komoot's OpenStreetMap search.
    static let host = "photon.komoot.io"
    static let userAgent = "Terpoir"

    struct Refused: Error {}

    static func allows(_ url: URL, enabled: Bool) -> Bool {
        enabled && url.scheme == "https" && url.host == host
    }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent]
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    /// The body of a GET to `url`, if the gateway lets it out.
    static func get(_ url: URL, enabled: () -> Bool) async throws -> Data {
        guard allows(url, enabled: enabled()) else { throw Refused() }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Refused() }
        return data
    }

    /// Refuses every redirect, which would leave the checked host.
    final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }
    }
}

/// Searches for a place by address or name, only when the user asks: on
/// OpenStreetMap through Photon, and with Apple's geocoder. Never sends the
/// phone's location.
struct PlaceSearch {
    var enabled: () -> Bool = { AddressSearch.isOn }

    /// The most places Apple's geocoder adds.
    static let phoneLimit = 5

    /// Photon's places for `query`; throws when the search fails.
    func openStreetMap(_ query: String) async throws -> [PlaceData] {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = SearchGateway.host
        parts.path = "/api"
        parts.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "10")]
        guard let url = parts.url else { throw SearchGateway.Refused() }
        let data = try await SearchGateway.get(url, enabled: enabled)
        return parsePlaceSearch(json: String(decoding: data, as: UTF8.self))
    }

    /// Apple's places for `query`; none when it fails or finds nothing.
    func phone(_ query: String) async -> [PlaceData] {
        guard enabled() else { return [] }
        let found = (try? await CLGeocoder().geocodeAddressString(query)) ?? []
        return found.prefix(Self.phoneLimit).compactMap(Self.place)
    }

    static func place(_ mark: CLPlacemark) -> PlaceData? {
        guard let at = mark.location?.coordinate else { return nil }
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        // A plain address's name is its street address.
        let name = [mark.name, street].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        guard let name else { return nil }
        let detail = [mark.name == street || mark.name == nil ? nil : street, mark.locality, mark.administrativeArea, mark.country]
            .compactMap { $0 }.filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
        return PlaceData(
            name: name, detail: detail,
            latE7: Int32((at.latitude * 1e7).rounded()), lonE7: Int32((at.longitude * 1e7).rounded()),
            accuracyM: accuracy(number: mark.subThoroughfare != nil, street: mark.thoroughfare != nil, town: mark.locality != nil)
        )
    }

    /// As Android's: how far a geocoder's place may reach, from how much of
    /// an address it found.
    static func accuracy(number: Bool, street: Bool, town: Bool) -> UInt32 {
        if number { return 25 }
        if street { return 200 }
        if town { return 2_000 }
        return 20_000
    }
}

/// Whether `name` is one Terpoir gave ("Spot N"), not the user's own, so a
/// picked place's name may replace it.
func isDefaultSpotName(_ name: String, prefix: String = "Spot") -> Bool {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return true }
    guard trimmed.hasPrefix(prefix + " ") else { return false }
    return Int(trimmed.dropFirst(prefix.count + 1)) != nil
}
