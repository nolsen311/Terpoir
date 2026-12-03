// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import UniformTypeIdentifiers

/// An export file, as the system's save sheet writes it.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    /// Encrypted exports are plain data; the plain-files export is a ZIP.
    static var writableContentTypes: [UTType] { [.data, .zip] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Export and import (as Android's "Your data" card): the whole journal as
/// one encrypted file only the recovery key opens, and merging such a file
/// of this same journal back in. Both are the user's own action, through
/// the system's file sheets; nothing is sent anywhere.
struct DataView: View {
    @ObservedObject var repo: JournalRepository
    let masterWrappedByRecovery: @MainActor () throws -> Data
    /// Replays the home tour.
    var showTour: () -> Void = {}

    @State private var exporting: ExportDocument?
    @State private var importing = false
    @State private var message: String?
    @State private var warnPlaintext = false
    @State private var plainExport: ExportDocument?
    @AppStorage(FolderSync.key) private var folderSyncOn = false
    @ObservedObject private var folderSync = FolderSync.shared
    @State private var choosingFolder = false
    /// A report offered under `message`, for failures the user can't fix.
    @State private var report: Reportable?

    var body: some View {
        Form {
            Section {
                Text("Export saves your whole journal as one encrypted file, and only your recovery key opens it, so keep the two apart. Use it to move to a new phone: choose \"I have a journal\" when setting Terpoir up there. Import merges an export of this same journal back in.")
                Button("Export", action: export)
                Button("Import") { importing = true }
            }
            if folderSyncOn {
                Section {
                    if let name = folderSync.folderName {
                        Text("Folder: \(name)")
                        switch folderSync.working {
                        case true?: Label("Working", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        case false?:
                            Text("The last sync didn't work. Check the folder is still there, then tap Sync.").foregroundStyle(.red)
                            ReportButton(report: Reportable("sync_failed"))
                        case nil: EmptyView()
                        }
                        Button("Sync", action: syncNow)
                    }
                    Button(folderSync.folderName == nil ? "Choose folder" : "Choose another folder") { choosingFolder = true }
                } header: {
                    Text("Sync through a folder")
                } footer: {
                    Text("Choose the same folder on each device. Only encrypted files go into it.")
                }
                .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                    guard case let .success(url) = result else { return }
                    do {
                        try folderSync.choose(url)
                        syncNow()
                    } catch {
                        message = "Terpoir couldn't keep access to that folder. Try another."
                    }
                }
            }
            Section {
                Button("Export as plain files (unencrypted)…") { warnPlaintext = true }
            }
            .fileExporter(
                isPresented: Binding(get: { plainExport != nil }, set: { if !$0 { plainExport = nil } }),
                document: plainExport,
                contentType: .zip,
                defaultFilename: "terpoir-plaintext-\(Self.today).zip"
            ) { result in
                switch result {
                case .success: message = "Saved, unencrypted. Keep it private and delete it when you're done."
                case let .failure(error):
                    message = "The export couldn't be saved. Try another place."
                    report = Reportable("export_save_failed", error: error)
                }
            }
            if let message {
                Text(message)
                if let report { ReportButton(report: report) }
            }
            Section {
                NavigationLink("Privacy Center") { PrivacyCenterView(repo: repo) }
                NavigationLink("App lock") { AutoLockView() }
                Button("Show me around", action: showTour)
            }
            Section {
                NavigationLink("What I track") { WhatITrackView(repo: repo) }
            } footer: {
                Text("Choose which details your journal keeps. Applies on every device you sync with.")
            }
            Section {
                NavigationLink("Open-source licences") { OpenSourceLicencesView() }
            }
        }
        .navigationTitle("Your data")
        .fileExporter(
            isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
            document: exporting,
            contentType: .data,
            defaultFilename: "terpoir-\(Self.today).terpoir"
        ) { result in
            switch result {
            case .success: message = "Saved. Only your recovery key opens it."
            case let .failure(error):
                message = "The export couldn't be saved. Try another place."
                report = Reportable("export_save_failed", error: error)
            }
        }
        .alert("Export without encryption?", isPresented: $warnPlaintext) {
            Button("Export unencrypted", role: .destructive, action: exportPlaintext)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This saves your whole journal as readable files (JSON and spreadsheet-friendly CSV, in one ZIP), to move it to another app or keep your own copy. Unlike everything else in Terpoir, they are not encrypted: anyone or any app that gets the file can read every session, note, product and spot in it.\n\nIf you save it in a cloud-synced folder (iCloud Drive, Google Drive, Dropbox and the like), it will be uploaded. Keep it somewhere private, and delete it when you're done.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case let .success(url) = result else { return }
            importFile(url)
        }
    }

    private static var today: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private func syncNow() {
        do {
            let outcome = try repo.syncThroughFolder(folderSync, masterWrappedByRecovery: masterWrappedByRecovery)
            if outcome?.needsUpdate == true {
                message = "Some of the folder's files are from a newer Terpoir. Update the app to read them."
            }
        } catch {}
    }

    private func export() {
        message = nil
        report = nil
        do {
            exporting = ExportDocument(data: try repo.exportArchive(masterWrappedByRecovery: masterWrappedByRecovery()))
        } catch {
            message = "The export couldn't be made. Try again."
            report = Reportable("export_failed", error: error)
        }
    }

    private func exportPlaintext() {
        message = nil
        report = nil
        do {
            plainExport = ExportDocument(data: try repo.exportPlaintextZip())
        } catch {
            message = "The export couldn't be made. Try again."
            report = Reportable("export_failed", error: error)
        }
    }

    private func importFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let count = try repo.importArchive(Data(contentsOf: url))
            message = count == 1 ? "Imported: 1 record added or updated." : "Imported: \(count) records added or updated."
        } catch is JournalRepository.NewerAppNeeded {
            message = "This was made by a newer version of Terpoir. Update the app, then try again. Nothing was changed."
        } catch {
            message = "That file isn't an export of this journal."
        }
    }
}
