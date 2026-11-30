// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import MapKit
import MapLibre
import SwiftUI

/// The crosshair's radius, which is also how exact a pick is on the ground.
let mapCrosshairRadius: CGFloat = 12

/// A pick's accuracy: the ground the crosshair covers, 5 m to 50 km, so a
/// pick made zoomed out is as vague as it looks (as on Android).
func mapPickAccuracy(metersPerPoint: Double) -> UInt32 {
    UInt32(min(max((metersPerPoint * Double(mapCrosshairRadius)).rounded(), 5), 50_000))
}

/// Reads the point under the crosshair from whichever map is showing.
final class MapReader {
    var pick: (() -> CurrentLocation.Fix?)?
}

/// "Pick on map": move the map until the circle is on the spot, then use
/// that point. No location permission is needed, and the phone's position
/// is never read. Shown only while the online map is on.
struct MapPickerView: View {
    @ObservedObject var repo: JournalRepository
    let start: CurrentLocation.Fix?
    let onPick: (CurrentLocation.Fix) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reader = MapReader()

    var body: some View {
        let provider = shownProvider
        ZStack {
            switch provider {
            case .apple:
                AppleMap(start: start, reader: reader)
            case .openFreeMap, .mapTiler:
                if let style = provider.styleURL(mapTilerKey: provider == .mapTiler ? repo.mapTilerKey() : nil) {
                    LibreMap(style: style, start: start, reader: reader)
                }
            }
            Circle()
                .stroke(Color.accentColor, lineWidth: 2)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
                .frame(width: mapCrosshairRadius * 2, height: mapCrosshairRadius * 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack {
                Text("Move the map until the circle is on the spot. Zoom in for a more exact point: the circle's size is how exact it is.")
                    .font(.footnote)
                    .padding(10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding()
                Spacer()
                if let attribution = provider.attribution {
                    Text(attribution)
                        .font(.caption2)
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        .padding(.bottom, 8)
                }
            }
        }
        .navigationTitle("Pick on map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Use this point") {
                    if let fix = reader.pick?() {
                        onPick(fix)
                        dismiss()
                    }
                }
            }
        }
    }

    /// MapTiler without a key in the journal (after a reset, or a restore
    /// on another phone) falls back to OpenFreeMap, and the flag is fixed.
    private var shownProvider: MapProvider {
        let chosen = OnlineMap.provider
        if chosen == .mapTiler, repo.mapTilerKey() == nil {
            OnlineMap.hasKey = false
            OnlineMap.provider = .openFreeMap
            return .openFreeMap
        }
        return chosen
    }
}

private func fix(_ at: CLLocationCoordinate2D, metersPerPoint: Double) -> CurrentLocation.Fix {
    CurrentLocation.Fix(
        latE7: Int32((at.latitude * 1e7).rounded()),
        lonE7: Int32((at.longitude * 1e7).rounded()),
        accuracyM: mapPickAccuracy(metersPerPoint: metersPerPoint)
    )
}

private func coordinate(_ fix: CurrentLocation.Fix) -> CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: Double(fix.latE7) / 1e7, longitude: Double(fix.lonE7) / 1e7)
}

/// OpenFreeMap or MapTiler, drawn by MapLibre through the gateway, with no
/// tile cache and the attribution drawn by the picker.
private struct LibreMap: UIViewRepresentable {
    let style: URL
    let start: CurrentLocation.Fix?
    let reader: MapReader

    func makeUIView(context: Context) -> MLNMapView {
        MapGateway.install()
        let map = MLNMapView(frame: .zero, styleURL: style)
        map.attributionButton.isHidden = true
        map.compassView.isHidden = true
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsUserLocation = false
        if let start {
            map.setCenter(coordinate(start), zoomLevel: 16, animated: false)
        } else {
            map.zoomLevel = 1
        }
        reader.pick = { [weak map] in
            guard let map else { return nil }
            let center = map.centerCoordinate
            return fix(center, metersPerPoint: map.metersPerPoint(atLatitude: center.latitude))
        }
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {}
}

/// Apple Maps, only when it was chosen; MapKit does its own networking.
private struct AppleMap: View {
    let start: CurrentLocation.Fix?
    let reader: MapReader
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        GeometryReader { geo in
            Map(position: $position, interactionModes: [.pan, .zoom])
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .onMapCameraChange(frequency: .continuous) { context in
                    let region = context.region
                    let height = geo.size.height
                    reader.pick = {
                        guard height > 0 else { return nil }
                        return fix(region.center, metersPerPoint: region.span.latitudeDelta * 111_320 / height)
                    }
                }
                .onAppear {
                    if let start {
                        position = .region(MKCoordinateRegion(center: coordinate(start), latitudinalMeters: 500, longitudinalMeters: 500))
                    } else {
                        position = .region(MKCoordinateRegion(.world))
                    }
                }
        }
    }
}
