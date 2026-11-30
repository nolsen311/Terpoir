// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import CoreLocation
import Foundation

/// One location fix, taken only while the app is open and only when asked
/// (docs/design-decisions.md, "Location and saved spots"): approximate by
/// default, precise only on request. Nothing is registered with iOS, and
/// the fix isn't kept; reverse lookup (coordinates to an address) never
/// happens.
@MainActor
final class CurrentLocation: NSObject, CLLocationManagerDelegate {
    /// A fix in the core's units: degrees × 10⁷, and its accuracy in metres.
    struct Fix: Equatable {
        let latE7: Int32
        let lonE7: Int32
        let accuracyM: UInt32
    }

    enum Problem: Error { case denied, failed }

    private let manager = CLLocationManager()
    private var authorization: CheckedContinuation<Void, Never>?
    private var fix: CheckedContinuation<Fix, Error>?

    override init() {
        super.init()
        manager.delegate = self
    }

    /// Whether "While Using" was given; nil before it's been asked.
    var allowed: Bool? {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return true
        case .denied, .restricted: return false
        default: return nil
        }
    }

    /// One fix. `precise` asks iOS for full accuracy for this once, when the
    /// user allowed only approximate location.
    func get(precise: Bool) async throws -> Fix {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorization = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard allowed == true else { throw Problem.denied }
        if precise, manager.accuracyAuthorization == .reducedAccuracy {
            try? await manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "PreciseSpot")
        }
        manager.desiredAccuracy = precise ? kCLLocationAccuracyBest : kCLLocationAccuracyReduced
        return try await withCheckedThrowingContinuation { continuation in
            fix = continuation
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard manager.authorizationStatus != .notDetermined else { return }
            authorization?.resume()
            authorization = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let found = Self.fix(last.coordinate, accuracy: last.horizontalAccuracy)
        Task { @MainActor in
            fix?.resume(returning: found)
            fix = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            fix?.resume(throwing: Problem.failed)
            fix = nil
        }
    }

    /// Degrees to the core's units, rounded; accuracy rounded up to a metre.
    nonisolated static func fix(_ coordinate: CLLocationCoordinate2D, accuracy: CLLocationAccuracy) -> Fix {
        Fix(
            latE7: Int32((coordinate.latitude * 1e7).rounded()),
            lonE7: Int32((coordinate.longitude * 1e7).rounded()),
            accuracyM: UInt32(max(1, accuracy.rounded(.up)))
        )
    }
}

/// "Show nearby saved spots" (Android's "Show me"): off by default; with it
/// on, opening the journal takes one fix and shows the nearest saved spot.
/// Nothing is registered with iOS, so off has nothing to clean up.
enum ShowNearby {
    static let key = "privacy.show_nearby"

    static let toggle = PrivacyToggle(
        id: "show_nearby",
        title: "Show nearby saved spots",
        does: "When you open your journal, Terpoir checks your location once and shows a saved spot you're near, so you can log a session there.",
        leaves: "Nothing leaves your phone. The location is checked only while Terpoir is open, compared with your spots inside the encrypted journal, and not kept. Nothing is registered with iOS for alerts.",
        who: "iOS knows Terpoir asked for your location while open, as with any app. No one else sees your spots.",
        undo: "Turn it off here. You can also take away location access in Settings > Privacy & Security > Location Services.",
        defaultOn: false,
        onAction: {},
        offAction: {}
    )
}
