// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

/// "Find a place": a search runs only on Search, at OpenStreetMap (Photon)
/// and Apple's geocoder together; picking a result hands back where it is.
struct PlaceSearchView: View {
    var search = PlaceSearch()
    let onPick: (PlaceData) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var searching = false
    @State private var searched = false
    @State private var failed = false
    @State private var found: [PlaceData] = []
    @State private var phone: [PlaceData] = []

    var body: some View {
        List {
            Section {
                TextField("Address, or a business by its name", text: $text)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(run)
                Button("Search", action: run)
                    .disabled(searching || text.trimmingCharacters(in: .whitespaces).isEmpty)
                if searching { Text("Searching…").font(.footnote) }
                if failed {
                    Text("The search didn't go through. Check your connection and try again.")
                        .font(.footnote).foregroundStyle(.red)
                }
                if searched, !searching, !failed, found.isEmpty, phone.isEmpty {
                    Text("Nothing found. Try the street and town, or a different spelling.").font(.footnote)
                }
            }
            if !found.isEmpty {
                Section {
                    places(found)
                } header: {
                    Text("OpenStreetMap")
                } footer: {
                    Text("Search data © OpenStreetMap contributors (ODbL), via Photon by komoot")
                }
            }
            if !phone.isEmpty {
                Section("Apple's address lookup") { places(phone) }
            }
        }
        .navigationTitle("Find a place")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    private func places(_ list: [PlaceData]) -> some View {
        ForEach(Array(list.enumerated()), id: \.offset) { _, place in
            Button {
                onPick(place)
                dismiss()
            } label: {
                VStack(alignment: .leading) {
                    Text(place.name)
                    if !place.detail.isEmpty {
                        Text(place.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .foregroundStyle(.primary)
        }
    }

    /// One tap, one search: never while typing, never twice at once.
    private func run() {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, !searching else { return }
        searching = true
        failed = false
        Task {
            async let fromOsm: [PlaceData]? = try? search.openStreetMap(query)
            async let fromPhone = search.phone(query)
            let osm = await fromOsm
            phone = await fromPhone
            found = osm ?? []
            failed = osm == nil
            searched = true
            searching = false
        }
    }
}
