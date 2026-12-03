// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

/// Spots, as on Android (docs/design-decisions.md, "Spots: purpose types,
/// never relationships"): a name the user picks ("Spot N" by default, never
/// looked up from a location) and what it's for. A location is optional:
/// approximate, or precise only when asked, from one fix taken then, or
/// from a place found with the opt-in "Address search". Fields
/// this editor doesn't show yet (alerts, phones and licences from receipts)
/// are saved as they were.
let spotPurposes = ["blaze", "munch", "re_up", "chill"]
let spotPurposeCategory = "spot_purpose"

/// The first "Spot N" not taken, as Android's `nextSpotName`.
func nextSpotName(_ existing: [String], prefix: String = "Spot") -> String {
    let used = Set(existing.compactMap { name -> Int? in
        guard name.hasPrefix(prefix + " ") else { return nil }
        return Int(name.dropFirst(prefix.count + 1))
    })
    var n = 1
    while used.contains(n) { n += 1 }
    return "\(prefix) \(n)"
}

struct SpotEditor: View {
    @ObservedObject var repo: JournalRepository
    let id: String?
    @Environment(\.dismiss) private var dismiss

    @State private var kept: SpotData?
    @State private var name = ""
    @State private var purposes: [TagRefData] = []
    @State private var loaded = false
    @State private var newPurpose = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var fix: CurrentLocation.Fix?
    @State private var locating = false
    @State private var locationProblem: String?
    @State private var locationReport: Reportable?
    @State private var location: CurrentLocation?
    @State private var searchingPlace = false
    @State private var askSearch = false
    @State private var pickingOnMap = false
    @State private var askMap = false
    @State private var promptsHere = false
    @AppStorage(SpotWatch.promptsKey) private var promptsOn = false

    var body: some View {
        let custom = repo.tags(category: spotPurposeCategory)
        let customNames = Dictionary(uniqueKeysWithValues: custom.map { ($0.id, $0.data.name) })
        let offered = spotPurposes.map { TagRefData.builtin(slug: $0) } + custom.map { TagRefData.custom(id: $0.id) }
        Form {
            Section {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
            } footer: {
                Text("Pick any name. Terpoir never names a spot from its location.")
            }
            Section("What it's for") {
                ForEach(offered + purposes.filter { !offered.contains($0) }, id: \.self) { purpose in
                    CheckRow(title: tagLabel(purpose, customNames), on: purposes.contains(purpose)) {
                        purposes.toggle(purpose)
                    }
                }
                HStack {
                    TextField("New purpose", text: $newPurpose)
                    Button("Add") { addPurpose() }
                        .buttonStyle(.borderless)
                        .disabled(newPurpose.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section {
                if let fix {
                    Text("Location saved (within about \(fix.accuracyM) m).")
                } else {
                    Text("No location saved. A spot works fine as just a name.")
                }
                HStack {
                    Button { locate(precise: false) } label: { Label("Approximate", systemImage: "location.circle") }
                        .accessibilityLabel("Use approximate location")
                    Spacer()
                    Button { locate(precise: true) } label: { Label("Precise", systemImage: "location.fill") }
                        .accessibilityLabel("Use precise location")
                    if fix != nil {
                        Spacer()
                        Button(role: .destructive) { fix = nil } label: { Label("Remove", systemImage: "xmark") }
                            .accessibilityLabel("Remove location")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(locating)
                Button {
                    if OnlineMap.isOn { pickingOnMap = true } else { askMap = true }
                } label: { Label("Pick on a map", systemImage: "map") }
                    .buttonStyle(.borderless)
                    .disabled(locating)
                Button {
                    if AddressSearch.isOn { searchingPlace = true } else { askSearch = true }
                } label: { Label("Search for an address or a business", systemImage: "magnifyingglass") }
                    .buttonStyle(.borderless)
                    .disabled(locating)
                if locating { Text("Finding your location…").font(.footnote) }
                if let locationProblem { Text(locationProblem).font(.footnote).foregroundStyle(.red) }
                if let locationReport { ReportButton(report: locationReport) }
            } header: {
                Text("Location")
            } footer: {
                Text("Taken once, now, and kept only in your encrypted journal. Approximate is enough to know when you're near.")
            }
            // Purchase reminders: only on a Re-up Spot with a location.
            if promptsOn, fix != nil, purposes.contains(.builtin(slug: "re_up")) {
                Section {
                    Toggle("Remind me to log purchases here", isOn: $promptsHere)
                } footer: {
                    Text("When you leave after a few minutes here, Terpoir asks \"Quick log?\", never naming the shop.")
                }
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
            if id != nil {
                Button("Delete spot", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(id == nil ? "New spot" : "Edit spot")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .confirmationDialog("Delete this spot?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let id { try? repo.delete(id) }
                dismiss()
            }
        } message: {
            Text("Its key is destroyed, so it can't be recovered. Sessions and purchases there stay.")
        }
        .sheet(isPresented: $searchingPlace) {
            NavigationStack {
                PlaceSearchView { place in
                    fix = CurrentLocation.Fix(latE7: place.latE7, lonE7: place.lonE7, accuracyM: place.accuracyM)
                    locationProblem = nil
                    // A picked place may name the spot, never over a name the user chose.
                    if isDefaultSpotName(name) { name = place.name }
                }
            }
        }
        .sheet(isPresented: $pickingOnMap) {
            NavigationStack {
                MapPickerView(repo: repo, start: fix) { picked in
                    fix = picked
                    locationProblem = nil
                }
            }
        }
        .alert(OnlineMap.toggle.title, isPresented: $askMap) {
            Button("Turn on the map") {
                PrivacySettings().set(OnlineMap.toggle, on: true)
                pickingOnMap = true
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text([OnlineMap.toggle.does, OnlineMap.toggle.leaves, OnlineMap.toggle.who].joined(separator: "\n\n"))
        }
        .alert(AddressSearch.toggle.title, isPresented: $askSearch) {
            Button("Turn on and search") {
                PrivacySettings().set(AddressSearch.toggle, on: true)
                searchingPlace = true
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text([AddressSearch.toggle.does, AddressSearch.toggle.leaves, AddressSearch.toggle.who].joined(separator: "\n\n"))
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let id, let spot = repo.spot(id) {
            kept = spot
            name = spot.name
            purposes = spot.purposes
            promptsHere = spot.purchasePrompts
            if let lat = spot.latE7, let lon = spot.lonE7 {
                fix = CurrentLocation.Fix(latE7: lat, lonE7: lon, accuracyM: spot.accuracyM ?? 0)
            }
        } else {
            name = nextSpotName(repo.spots().map(\.data.name))
        }
    }

    private func locate(precise: Bool) {
        let manager = location ?? CurrentLocation()
        location = manager
        locating = true
        locationProblem = nil
        locationReport = nil
        Task {
            do {
                fix = try await manager.get(precise: precise)
            } catch CurrentLocation.Problem.denied {
                locationProblem = "Saving where a spot is needs location while Terpoir is open. You can allow it in Settings."
            } catch {
                locationProblem = "Couldn't get your location. Try again, or keep the spot as just a name."
                locationReport = Reportable("location_failed", error: error)
            }
            locating = false
        }
    }

    private func addPurpose() {
        let label = newPurpose.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return }
        do {
            let tag = try repo.saveTag(id: nil, TagData(name: label, category: spotPurposeCategory))
            purposes.append(.custom(id: tag))
            newPurpose = ""
        } catch {
            self.error = "The purpose couldn't be saved. Try again."
        }
    }

    private func save() {
        var spot = kept ?? SpotData(
            name: "", purposes: [], latE7: nil, lonE7: nil, accuracyM: nil, radiusM: nil, purchasePrompts: false
        )
        spot.name = name.trimmingCharacters(in: .whitespaces)
        spot.purposes = purposes
        spot.latE7 = fix?.latE7
        spot.lonE7 = fix?.lonE7
        spot.accuracyM = fix?.accuracyM
        // Kept as it was while reminders are off; needs a location and Re-up.
        if promptsOn {
            spot.purchasePrompts = promptsHere && fix != nil && purposes.contains(.builtin(slug: "re_up"))
        } else if fix == nil {
            spot.purchasePrompts = false
        }
        do {
            try repo.saveSpot(id: id, spot)
            dismiss()
        } catch {
            self.error = "The spot couldn't be saved. Try again."
        }
    }
}
