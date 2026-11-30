// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import Foundation
import MapLibre
import SwiftUI

/// Whose map the online map shows (docs/design-decisions.md, "Map
/// picker"): one at a time, never combined.
enum MapProvider: String, CaseIterable {
    /// OpenStreetMap through OpenFreeMap: no account or key. The default.
    case openFreeMap = "openfreemap"
    /// MapTiler, only with the user's own key.
    case mapTiler = "maptiler"
    /// Apple Maps (MapKit), only as an active choice.
    case apple

    /// The only hosts MapLibre may reach for this provider; Apple's map
    /// does its own networking and MapLibre gets none.
    var hosts: Set<String> {
        switch self {
        case .openFreeMap: return ["tiles.openfreemap.org"]
        case .mapTiler: return ["api.maptiler.com"]
        case .apple: return []
        }
    }

    /// The style MapLibre loads: none for Apple's map, or for MapTiler
    /// without a key.
    func styleURL(mapTilerKey: String?) -> URL? {
        switch self {
        case .openFreeMap: return URL(string: "https://tiles.openfreemap.org/styles/liberty")
        case .mapTiler: return mapTilerKey.flatMap { URL(string: "https://api.maptiler.com/maps/streets-v2/style.json?key=\($0)") }
        case .apple: return nil
        }
    }

    /// Drawn over the map, never behind an info button.
    var attribution: String? {
        switch self {
        case .openFreeMap: return "© OpenMapTiles, data from © OpenStreetMap contributors"
        case .mapTiler: return "© MapTiler © OpenStreetMap contributors"
        case .apple: return nil
        }
    }
}

/// "Online map" (Location, off by default) and its provider. Settings are
/// read from the app's defaults on every request, so a change applies at
/// once; the MapTiler key itself is in the encrypted journal.
enum OnlineMap {
    static let key = "privacy.online_map"
    static let providerKey = "map.provider"
    /// Whether a MapTiler key is saved, so turning the map on can choose
    /// MapTiler; corrected when the journal turns out to have none.
    static let hasKeyKey = "map.maptiler_key_saved"
    /// Whether MapLibre has run on this phone, so there's something to delete.
    static let usedKey = "map.used"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    static var provider: MapProvider {
        get { MapProvider(rawValue: UserDefaults.standard.string(forKey: providerKey) ?? "") ?? .openFreeMap }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: providerKey) }
    }

    static var hasKey: Bool {
        get { UserDefaults.standard.bool(forKey: hasKeyKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasKeyKey) }
    }

    static let toggle = PrivacyToggle(
        id: "online_map",
        title: "Online map",
        does: "Lets you pick a spot's location on a map instead of using your phone's location. The map comes over the internet from OpenFreeMap, a free map service with no account or key, from MapTiler if you add your own MapTiler key, or from Apple Maps if you choose it.",
        leaves: "While you use the map, your IP address and the areas you look at go to the map provider. Looking around a spot shows roughly where it is. Nothing from your journal is sent. OpenFreeMap and MapTiler map images aren't kept on your phone.",
        who: "The map provider sees the areas you view and your IP address: OpenFreeMap, a free service run by one person on donations; MapTiler, a map company, if you chose it; or Apple, if you chose Apple Maps. Your internet provider can see which one you use, but not which areas.",
        undo: "Turn it off here. Terpoir stops all map requests, deletes anything its map stored and goes back to OpenFreeMap. Locations you already picked stay with your spots, and a saved MapTiler key stays until you remove it. Apple Maps keeps its own cache, which Terpoir can't clear.",
        defaultOn: false,
        // On chooses MapTiler when a key is saved, else OpenFreeMap; Apple
        // Maps is only ever chosen by hand.
        onAction: { OnlineMap.provider = OnlineMap.hasKey ? .mapTiler : .openFreeMap },
        offAction: {
            OnlineMap.provider = .openFreeMap
            MapGateway.forget()
        }
    )

    /// Apple Maps' card, shown before it's chosen.
    static let appleCard = """
    Apple Maps draws the map instead of OpenFreeMap. Apple sees your IP address and the areas you look at, through iOS, which is tied more closely to your device and Apple Account than the other providers. Apple Maps does its own networking and keeps its own cache, which Terpoir can't clear. Nothing from your journal is sent.
    """

    /// The MapTiler key's card, shown with its field.
    static let mapTilerCard = """
    With your own MapTiler key, the map comes from MapTiler instead. Get a key from your MapTiler account and paste it here. It's kept encrypted with your journal on this phone only, and never synced or exported. MapTiler sees your IP address, the areas you look at and your key, which identifies your MapTiler account. Your use counts against your MapTiler plan.
    """

    /// A key MapTiler could have issued: 1 to 128 letters and digits.
    static func validKey(_ key: String) -> Bool {
        !key.isEmpty && key.count <= 128 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

/// MapLibre's only way onto the network, as Android's `MapGateway`: every
/// request is refused before any connection unless the map is on and it
/// goes over HTTPS to the chosen provider's hosts. No cache, no cookies, no
/// redirects, and the plain User-Agent `Terpoir`.
enum MapGateway {
    static func allows(_ url: URL, enabled: Bool, provider: MapProvider) -> Bool {
        guard enabled, url.scheme == "https", let host = url.host else { return false }
        return provider.hosts.contains(host)
    }

    /// The session requests are made with once allowed.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: SearchGateway.NoRedirects(), delegateQueue: nil)
    }()

    /// Points MapLibre at the gateway with no tile cache. Called before any
    /// map view is made.
    static func install() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.protocolClasses = [MapGuard.self]
        MLNNetworkConfiguration.sharedManager.sessionConfiguration = configuration
        MLNOfflineStorage.shared.setMaximumAmbientCacheSize(0) { _ in }
        UserDefaults.standard.set(true, forKey: OnlineMap.usedKey)
    }

    /// The off-action: deletes what MapLibre stored, if it ever ran.
    static func forget() {
        guard UserDefaults.standard.bool(forKey: OnlineMap.usedKey) else { return }
        MLNOfflineStorage.shared.resetDatabase { _ in }
        UserDefaults.standard.removeObject(forKey: OnlineMap.usedKey)
    }
}

/// Sits in MapLibre's session: refuses what the gateway doesn't allow, and
/// sends the rest through the gateway's own session.
final class MapGuard: URLProtocol {
    /// The request's copy, sent through the gateway's session. (Not `task`:
    /// URLProtocol has one of its own.)
    private var upstream: URLSessionDataTask?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, MapGateway.allows(url, enabled: OnlineMap.isOn, provider: OnlineMap.provider) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        var outgoing = request
        outgoing.setValue("Terpoir", forHTTPHeaderField: "User-Agent")
        outgoing.setValue(nil, forHTTPHeaderField: "Cookie")
        upstream = MapGateway.session.dataTask(with: outgoing) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                self.client?.urlProtocol(self, didFailWithError: error)
                return
            }
            if let response {
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data {
                self.client?.urlProtocol(self, didLoad: data)
            }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        upstream?.resume()
    }

    override func stopLoading() {
        upstream?.cancel()
    }
}

/// The Privacy Center's "Map provider", while the map is on: OpenFreeMap,
/// MapTiler with the user's own key, or Apple Maps after its card.
struct MapProviderSection: View {
    @ObservedObject var repo: JournalRepository
    @State private var provider = OnlineMap.provider
    @State private var keyText = ""
    @State private var hasKey = false
    @State private var askingApple = false
    @State private var problem: String?

    var body: some View {
        Section {
            CheckRow(title: "OpenFreeMap (no account or key)", on: provider == .openFreeMap) { choose(.openFreeMap) }
            CheckRow(title: "MapTiler (your own key)", on: provider == .mapTiler) {
                if hasKey { choose(.mapTiler) } else { problem = "Save a MapTiler key below first." }
            }
            CheckRow(title: "Apple Maps", on: provider == .apple) { askingApple = true }
            Text("Only the chosen provider is ever contacted, and only while the online map is on. OpenFreeMap is free and run by one person on donations, so it could stop working one day.")
                .font(.footnote)
            Text(OnlineMap.mapTilerCard).font(.footnote)
            if hasKey {
                Text("A MapTiler key is saved on this phone.").font(.footnote)
                Button("Remove key", role: .destructive, action: removeKey)
            } else {
                SecureField("MapTiler API key", text: $keyText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save key and use MapTiler", action: saveKey)
                    .disabled(keyText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Map provider")
        }
        .onAppear {
            hasKey = repo.mapTilerKey() != nil
            OnlineMap.hasKey = hasKey
            provider = OnlineMap.provider
        }
        .alert("Use Apple Maps?", isPresented: $askingApple) {
            Button("Use Apple Maps") { choose(.apple) }
            Button("Not now", role: .cancel) {}
        } message: {
            Text(OnlineMap.appleCard)
        }
    }

    private func choose(_ choice: MapProvider) {
        OnlineMap.provider = choice
        provider = choice
        problem = nil
    }

    private func saveKey() {
        let key = keyText.trimmingCharacters(in: .whitespaces)
        guard OnlineMap.validKey(key) else {
            problem = "A MapTiler key has only letters and digits."
            return
        }
        do {
            try repo.setMapTilerKey(key)
            keyText = ""
            hasKey = true
            OnlineMap.hasKey = true
            choose(.mapTiler)
        } catch {
            problem = "The key couldn't be saved. Try again."
        }
    }

    private func removeKey() {
        do {
            try repo.setMapTilerKey(nil)
            hasKey = false
            OnlineMap.hasKey = false
            if provider == .mapTiler { choose(.openFreeMap) }
        } catch {
            problem = "The key couldn't be removed. Try again."
        }
    }
}
