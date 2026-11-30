// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

final class OnlineMapTests: XCTestCase {
    func testTheGatewayLetsOutOnlyTheChosenProviderWhileOn() throws {
        let tiles = try XCTUnwrap(URL(string: "https://tiles.openfreemap.org/styles/liberty"))
        let mapTiler = try XCTUnwrap(URL(string: "https://api.maptiler.com/maps/streets-v2/style.json?key=a"))
        XCTAssertTrue(MapGateway.allows(tiles, enabled: true, provider: .openFreeMap))
        XCTAssertFalse(MapGateway.allows(tiles, enabled: false, provider: .openFreeMap))
        XCTAssertFalse(MapGateway.allows(mapTiler, enabled: true, provider: .openFreeMap))
        XCTAssertTrue(MapGateway.allows(mapTiler, enabled: true, provider: .mapTiler))
        XCTAssertFalse(MapGateway.allows(try XCTUnwrap(URL(string: "http://tiles.openfreemap.org/")), enabled: true, provider: .openFreeMap))
        // With Apple's map chosen, MapLibre may reach nothing.
        XCTAssertFalse(MapGateway.allows(tiles, enabled: true, provider: .apple))
    }

    func testEachProviderHasItsStyleAndAttribution() {
        XCTAssertEqual(MapProvider.openFreeMap.styleURL(mapTilerKey: nil)?.host, "tiles.openfreemap.org")
        XCTAssertNil(MapProvider.mapTiler.styleURL(mapTilerKey: nil))
        XCTAssertEqual(MapProvider.mapTiler.styleURL(mapTilerKey: "abc123")?.host, "api.maptiler.com")
        XCTAssertNil(MapProvider.apple.styleURL(mapTilerKey: nil))
        XCTAssertEqual(MapProvider.openFreeMap.attribution, "© OpenMapTiles, data from © OpenStreetMap contributors")
        XCTAssertTrue(OnlineMap.validKey("Ab12"))
        XCTAssertFalse(OnlineMap.validKey("ab 12"))
        XCTAssertFalse(OnlineMap.validKey(""))
        XCTAssertFalse(OnlineMap.toggle.defaultOn)
    }

    func testAPickIsAsExactAsTheCircleOnTheGround() {
        XCTAssertEqual(mapPickAccuracy(metersPerPoint: 0.01), 5)
        XCTAssertEqual(mapPickAccuracy(metersPerPoint: 2), 24)
        XCTAssertEqual(mapPickAccuracy(metersPerPoint: 1_000_000), 50_000)
    }
}
