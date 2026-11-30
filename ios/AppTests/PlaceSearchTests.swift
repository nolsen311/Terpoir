// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import XCTest
@testable import Terpoir

final class PlaceSearchTests: XCTestCase {
    func testTheGatewayLetsOutOnlyHttpsToPhotonWhileOn() throws {
        let photon = try XCTUnwrap(URL(string: "https://photon.komoot.io/api?q=x"))
        XCTAssertTrue(SearchGateway.allows(photon, enabled: true))
        XCTAssertFalse(SearchGateway.allows(photon, enabled: false))
        XCTAssertFalse(SearchGateway.allows(try XCTUnwrap(URL(string: "http://photon.komoot.io/api")), enabled: true))
        XCTAssertFalse(SearchGateway.allows(try XCTUnwrap(URL(string: "https://example.com/api")), enabled: true))
        XCTAssertFalse(SearchGateway.allows(try XCTUnwrap(URL(string: "https://photon.komoot.io.example.com/")), enabled: true))
    }

    func testSearchingWhileOffSendsNothing() async {
        let search = PlaceSearch(enabled: { false })
        do {
            _ = try await search.openStreetMap("anything")
            XCTFail("A search went out with the toggle off")
        } catch {}
        let phone = await search.phone("anything")
        XCTAssertTrue(phone.isEmpty)
    }

    func testAPickedPlaceNamesOnlyASpotTerpoirNamed() {
        XCTAssertTrue(isDefaultSpotName("Spot 3"))
        XCTAssertTrue(isDefaultSpotName("  "))
        XCTAssertFalse(isDefaultSpotName("Spot on"))
        XCTAssertFalse(isDefaultSpotName("The Green Room"))
        // Address search is off until turned on, and its accuracies match Android's.
        XCTAssertFalse(AddressSearch.toggle.defaultOn)
        XCTAssertEqual(PlaceSearch.accuracy(number: true, street: true, town: true), 25)
        XCTAssertEqual(PlaceSearch.accuracy(number: false, street: true, town: true), 200)
        XCTAssertEqual(PlaceSearch.accuracy(number: false, street: false, town: true), 2_000)
        XCTAssertEqual(PlaceSearch.accuracy(number: false, street: false, town: false), 20_000)
    }
}
