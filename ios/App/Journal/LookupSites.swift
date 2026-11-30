// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

/// "Look up on the web" (docs/design-decisions.md, "Catalog lookups"), as on
/// Android: a strain opens a site the user saved in their browser, searching
/// for it. Terpoir fetches nothing; the sites live in the encrypted journal,
/// synced, and the toggle's off-action deletes them everywhere.
enum WebLookup {
    static let key = "privacy.web_lookups"

    static let toggle = PrivacyToggle(
        id: "web_lookups",
        title: "Look up on the web",
        does: "Adds “Look up on the web” to strains: it opens a site you saved in your browser, searching for that strain. You choose the sites; Terpoir keeps the list in your encrypted journal and never visits them itself.",
        leaves: "When you use it, your browser sends the strain's name to the site you picked.",
        who: "That site, its trackers and its host learn your IP address, when you looked and which strain. Your network provider can see which site you visited. Your list of sites stays in your journal.",
        undo: "Turn it off here: that also deletes your saved sites, on every device. Pages you opened stay in your browser's history until you clear it.",
        defaultOn: false,
        // The off-action needs the journal, so the Privacy Center runs it
        // (`JournalRepository.forgetLookupSites`).
        onAction: {},
        offAction: {}
    )

    /// The site template for what the user entered: an address of a search
    /// they did for `searched`, or, with nothing searched, a template typed
    /// with `{strain}`. Nil when neither works.
    static func template(address: String, searched: String) -> String? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched = searched.trimmingCharacters(in: .whitespaces)
        if !searched.isEmpty {
            return lookupTemplateFromExample(address: address, example: searched)
        }
        return lookupTemplateValid(template: address) ? address : nil
    }
}

/// The saved lookup sites: added from a search's address, removed by swiping.
struct LookupSitesView: View {
    @ObservedObject var repo: JournalRepository
    @State private var name = ""
    @State private var address = ""
    @State private var searched = ""
    @State private var error: String?

    var body: some View {
        let _ = repo.revision
        Form {
            Section("Lookup sites") {
                let sites = repo.lookupSites()
                if sites.isEmpty {
                    Text("No sites yet.").foregroundStyle(.secondary)
                }
                ForEach(sites, id: \.id) { site in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(site.name)
                        Text(site.template).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .onDelete { offsets in
                    for i in offsets { try? repo.deleteLookupSite(sites[i].id) }
                }
            }
            Section {
                TextField("Site name", text: $name)
                TextField("Address of a search", text: $address)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Strain you searched for", text: $searched)
                if let error {
                    Text(error).foregroundStyle(.red).font(.footnote)
                }
                Button("Add", action: add)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || address.isEmpty)
            } header: {
                Text("Add a site")
            } footer: {
                Text("To add a site, search it in your browser for any strain, then copy the address of the results page here with the strain you searched for. Or type an address with {strain} where the name goes.")
            }
        }
        .navigationTitle("Lookup sites")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        guard let template = WebLookup.template(address: address, searched: searched) else {
            error = "Couldn't find that strain in the address. Check both, and that the address starts with https://."
            return
        }
        do {
            try repo.saveLookupSite(name: name.trimmingCharacters(in: .whitespaces), template: template)
            name = ""
            address = ""
            searched = ""
            error = nil
        } catch {
            self.error = "The site couldn't be saved. Try again."
        }
    }
}

/// "Look up on the web" on a strain: a menu of the saved sites, each opening
/// the browser searching for `strain`.
struct WebLookupMenu: View {
    @ObservedObject var repo: JournalRepository
    let strain: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        let sites = repo.lookupSites()
        Menu {
            ForEach(sites, id: \.id) { site in
                if let address = lookupAddress(template: site.template, strain: strain), let url = URL(string: address) {
                    Button(site.name) { openURL(url) }
                }
            }
            if sites.isEmpty {
                Text("No sites yet: add them in the Privacy Center, under Catalogs.")
            }
        } label: {
            Label("Look up on the web", systemImage: "safari")
        }
        .disabled(strain.trimmingCharacters(in: .whitespaces).isEmpty)
    }
}
