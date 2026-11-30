// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI

/// One bundled third-party component and its licence texts.
struct Notice: Identifiable, Hashable {
    let section: String
    let name: String
    let version: String
    let license: String
    let url: String
    let note: String
    let texts: [String]

    var id: String { "\(section):\(note):\(name):\(version)" }
    /// The name, with the version when there is one.
    var title: String { version.isEmpty ? name : "\(name) \(version)" }
}

/// A section of the list, such as "Rust core".
struct NoticeSection: Identifiable {
    let title: String
    let notices: [Notice]

    var id: String { title }
}

/// The third-party components the app bundles, with their licence texts,
/// as on Android (docs/design-decisions.md, "Open-source licences").
/// scripts/build-core.sh generates the list from the dependency manifests
/// (the core's Cargo.lock, project.yml's Swift packages) into the bundle's
/// `notices/` folder. Nothing is fetched.
enum OpenSourceLicences {
    /// The bundle folder the build puts the lists in.
    static let folder = "notices"

    /// One generated list (format 1): components that point into a table of texts.
    private struct NoticeList: Decodable {
        struct Component: Decodable {
            let section: String
            let name: String
            let version: String
            let license: String
            let url: String?
            let note: String?
            let texts: [Int]
        }
        let format: Int
        let components: [Component]
        let texts: [String]
    }

    /// Every list in the bundle, in file name order; empty if there's none.
    static func load(bundle: Bundle = .main) -> [Notice] {
        guard let dir = bundle.url(forResource: folder, withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .flatMap { (try? Data(contentsOf: $0)).flatMap(parse) ?? [] }
    }

    /// Parses one list; nil if it isn't one this app reads.
    static func parse(_ data: Data) -> [Notice]? {
        guard let list = try? JSONDecoder().decode(NoticeList.self, from: data), list.format == 1 else { return nil }
        return list.components.map { c in
            Notice(
                section: c.section, name: c.name, version: c.version, license: c.license,
                url: c.url ?? "", note: c.note ?? "",
                texts: c.texts.compactMap { list.texts.indices.contains($0) ? list.texts[$0] : nil }
            )
        }
    }

    /// The notices by section, sections in the order they first appear.
    static func sections(_ notices: [Notice]) -> [NoticeSection] {
        var order: [String] = []
        var bySection: [String: [Notice]] = [:]
        for notice in notices {
            if bySection[notice.section] == nil { order.append(notice.section) }
            bySection[notice.section, default: []].append(notice)
        }
        return order.map { NoticeSection(title: $0, notices: bySection[$0] ?? []) }
    }
}

/// "Your data", "Open-source licences": every bundled third-party component
/// by section, and on tapping one, its licence texts. Links are shown as
/// text, never opened.
struct OpenSourceLicencesView: View {
    @State private var sections: [NoticeSection] = []

    var body: some View {
        List {
            Section {
                Text("Terpoir is free software, under the GNU General Public License, version 3 or later. It is built with these components from other projects, each under its own licence. Tap one to read its licence.")
            }
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.notices) { notice in
                        NavigationLink {
                            NoticeView(notice: notice)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(notice.title)
                                Text(notice.license).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Open-source licences")
        .task {
            if sections.isEmpty {
                let notices = await Task.detached { OpenSourceLicences.load() }.value
                sections = OpenSourceLicences.sections(notices)
            }
        }
    }
}

/// One component: what it is, then each of its licence texts as written.
private struct NoticeView: View {
    let notice: Notice

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Licence: \(notice.license)")
                if !notice.note.isEmpty { Text(notice.note) }
                if !notice.url.isEmpty {
                    Text(verbatim: notice.url).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                }
                ForEach(Array(notice.texts.enumerated()), id: \.offset) { index, text in
                    if index > 0 { Divider() }
                    Text(verbatim: text)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .navigationTitle(notice.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
