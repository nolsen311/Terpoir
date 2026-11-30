// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import CryptoKit
import Foundation
import TerpoirCore

/// Sync through a folder the user picks in Files, as Android's `FolderSync`
/// (docs/design-decisions.md, "Folder sync"): iCloud Drive, a Syncthing
/// folder (through an app that offers one), or another cloud's Files
/// provider. Terpoir holds no credentials and has no network access for it;
/// whatever syncs the folder moves the files.
///
/// Only ciphertext reaches the folder: the core's sync blobs, padded and
/// under random names. Merging happens in the core. Each sync imports every
/// blob not seen before, then writes this device's full state only when it
/// changed since this device last wrote ([mustWrite]), removes this
/// device's previous blobs, and keeps `terpoir.key` (the master key wrapped
/// by the recovery key) for restoring a new device.
@MainActor
final class FolderSync: ObservableObject {
    static let key = "privacy.folder_sync"
    static let shared = FolderSync()

    /// Whether the last sync worked: nil before the first.
    @Published private(set) var working: Bool?
    @Published private(set) var lastSync: Date?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        working = defaults.object(forKey: Keys.ok) as? Bool
        lastSync = defaults.object(forKey: Keys.last) as? Date
    }

    /// The folder's name, if one was chosen.
    var folderName: String? { resolve()?.lastPathComponent }

    /// Keeps access to `url`, the folder the user picked, across launches.
    func choose(_ url: URL) throws {
        // False for a folder that needs no scope (the app's own); access
        // then works without it.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let previous = defaults.data(forKey: Keys.bookmark)
        if previous != bookmark { forgetState() }
        defaults.set(bookmark, forKey: Keys.bookmark)
    }

    /// The toggle's off-action: forgets the folder and what was seen and
    /// written. Files already in the folder stay there, encrypted.
    func forget() {
        defaults.removeObject(forKey: Keys.bookmark)
        forgetState()
    }

    /// Syncs once; nil without a folder. Throws when the folder can't be
    /// read or written.
    @discardableResult
    func sync(journal: Journal, masterWrappedByRecovery: () throws -> Data) throws -> Outcome? {
        guard let folder = resolve() else { return nil }
        do {
            let outcome = try syncWith(folder, journal: journal, masterWrappedByRecovery: masterWrappedByRecovery)
            record(ok: true)
            return outcome
        } catch {
            record(ok: false)
            throw error
        }
    }

    struct Outcome: Equatable {
        let imported: Int
        let written: Int
        let needsUpdate: Bool
    }

    enum SyncError: Error { case noAccess, notKept }

    private func syncWith(_ folder: URL, journal: Journal, masterWrappedByRecovery: () throws -> Data) throws -> Outcome {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let files = FileManager.default
        var seen = Set(defaults.stringArray(forKey: Keys.seen) ?? [])
        let own = Set(defaults.stringArray(forKey: Keys.own) ?? [])

        // 1. Import what is new; a blob that fails is left for next time.
        var imported = 0
        var needsUpdate = false
        for name in try blobNames(in: folder) where !seen.contains(name) && !own.contains(name) {
            guard let bytes = try? coordinatedRead(folder.appendingPathComponent(name)) else { continue }
            do {
                _ = try journal.importSyncBlob(bytes: bytes, nowMs: UInt64(Date().timeIntervalSince1970 * 1000))
                seen.insert(name)
                imported += 1
            } catch CoreError.NewerVersion {
                needsUpdate = true
            } catch {}
        }

        // 2. Write this device's state, only when it changed (after the
        //    imports, so a merge that changed something is written too).
        let fingerprint = try journal.syncStateFingerprint()
        let now = Date()
        let writing = mustWrite(
            fingerprint: fingerprint,
            written: defaults.string(forKey: Keys.writtenState),
            own: own,
            present: Set(try blobNames(in: folder))
        )
        if mustProbe(writing: writing, working: working, lastProbe: defaults.object(forKey: Keys.probed) as? Date, now: now) {
            try probe(folder)
            defaults.set(now, forKey: Keys.probed)
        }
        var written: [String] = []
        if writing {
            for blob in try journal.exportSyncBlobs() {
                let name = blob.name + ".terpoir"
                let partial = folder.appendingPathComponent(name + ".partial")
                try coordinatedWrite(blob.bytes, to: partial)
                try? files.removeItem(at: folder.appendingPathComponent(name))
                try files.moveItem(at: partial, to: folder.appendingPathComponent(name))
                written.append(name)
            }
        }

        // 3. This device's previous blobs, and stray partial files.
        for name in try files.contentsOfDirectory(atPath: folder.path) {
            let stale = writing && own.contains(name) && !written.contains(name)
            if stale || (name.hasSuffix(".terpoir.partial")) {
                try? files.removeItem(at: folder.appendingPathComponent(name))
            }
        }
        try writeKeyFile(folder, masterWrappedByRecovery: masterWrappedByRecovery)

        let present = Set(try blobNames(in: folder))
        defaults.set(Array(seen.intersection(present)), forKey: Keys.seen)
        defaults.set(writing ? written : Array(own), forKey: Keys.own)
        if writing { defaults.set(fingerprint, forKey: Keys.writtenState) }
        return Outcome(imported: imported, written: written.count, needsUpdate: needsUpdate)
    }

    /// Writes a small file, reads it back and deletes it, so a folder that
    /// can't keep files fails.
    private func probe(_ folder: URL) throws {
        let url = folder.appendingPathComponent("terpoir-check.tmp")
        let bytes = Data("Terpoir folder check".utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        try coordinatedWrite(bytes, to: url)
    }

    /// `terpoir.key`: written when the folder has none; this device replaces
    /// only the copy it wrote, and only when its own copy changed.
    private func writeKeyFile(_ folder: URL, masterWrappedByRecovery: () throws -> Data) throws {
        guard let wrapped = try? masterWrappedByRecovery(),
              let bytes = try? syncFolderKeyFile(masterWrappedByRecovery: wrapped) else { return }
        let url = folder.appendingPathComponent("terpoir.key")
        let digest = Self.sha256(bytes)
        if FileManager.default.fileExists(atPath: url.path) {
            guard let current = try? coordinatedRead(url) else { return }
            let ours = defaults.string(forKey: Keys.keyWritten)
            if ours != Self.sha256(current) || ours == digest { return }
            try FileManager.default.removeItem(at: url)
        }
        try coordinatedWrite(bytes, to: url)
        defaults.set(digest, forKey: Keys.keyWritten)
    }

    private func blobNames(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter(isBlobName)
    }

    /// Reads through a file coordinator, so a cloud provider downloads it first.
    private func coordinatedRead(_ url: URL) throws -> Data {
        var result: Result<Data, Error> = .failure(SyncError.noAccess)
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readable in
            result = Result { try Data(contentsOf: readable) }
        }
        if let coordError { throw coordError }
        return try result.get()
    }

    /// Writes through a file coordinator, then reads it back.
    private func coordinatedWrite(_ data: Data, to url: URL) throws {
        var result: Result<Void, Error> = .failure(SyncError.noAccess)
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { writable in
            result = Result { try data.write(to: writable, options: .atomic) }
        }
        if let coordError { throw coordError }
        try result.get()
        guard (try? coordinatedRead(url)) == data else { throw SyncError.notKept }
    }

    private func resolve() -> URL? {
        guard let bookmark = defaults.data(forKey: Keys.bookmark) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private func record(ok: Bool) {
        working = ok
        defaults.set(ok, forKey: Keys.ok)
        if ok {
            lastSync = Date()
            defaults.set(lastSync, forKey: Keys.last)
        }
    }

    private func forgetState() {
        for key in [Keys.seen, Keys.own, Keys.writtenState, Keys.probed, Keys.ok, Keys.last, Keys.keyWritten] {
            defaults.removeObject(forKey: key)
        }
        working = nil
        lastSync = nil
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private enum Keys {
        static let bookmark = "folder_sync.bookmark"
        static let seen = "folder_sync.seen"
        static let own = "folder_sync.own"
        static let writtenState = "folder_sync.written_state"
        static let probed = "folder_sync.probed"
        static let ok = "folder_sync.ok"
        static let last = "folder_sync.last"
        static let keyWritten = "folder_sync.key_written"
    }

    static let toggle = PrivacyToggle(
        id: "folder_sync",
        title: "Sync through a folder",
        does: "Keeps this journal in step with your other devices through a folder you choose in Files, such as one in iCloud Drive. Choose the same folder on each device. It syncs when you open Terpoir, after edits, and when you tap Sync.",
        leaves: "Only encrypted files go into the folder, under random names, plus terpoir.key: your journal's key locked by your recovery key, so a new device can restore from the folder. Whatever syncs the folder (iCloud, or another app) moves them.",
        who: "Whoever runs the folder's storage sees how many files there are, their sizes and when they change, never what's in them. Anyone with the folder and your recovery key could open the journal, as with an export.",
        undo: "Turn it off here. Terpoir forgets the folder; the encrypted files already in it stay until you delete them.",
        defaultOn: false,
        onAction: {},
        offAction: { Task { @MainActor in FolderSync.shared.forget() } }
    )
}

/// A sync blob's file name: 32 lower-case hex digits and `.terpoir`.
func isBlobName(_ name: String) -> Bool {
    guard name.hasSuffix(".terpoir") else { return false }
    let stem = name.dropLast(".terpoir".count)
    return stem.count == 32 && stem.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
}

/// Whether a sync writes this device's state (as Android's `mustWrite`):
/// when it changed since this device last wrote, or its own files aren't
/// all in the folder.
func mustWrite(fingerprint: String, written: String?, own: Set<String>, present: Set<String>) -> Bool {
    written != fingerprint || own.isEmpty || !own.isSubset(of: present)
}

/// Whether a sync writes the probe file first (as Android's `mustProbe`):
/// only when it writes nothing else, after a first or failed sync, or once a
/// day.
func mustProbe(writing: Bool, working: Bool?, lastProbe: Date?, now: Date) -> Bool {
    guard !writing else { return false }
    guard working == true, let lastProbe else { return true }
    let age = now.timeIntervalSince(lastProbe)
    return age < 0 || age >= 24 * 60 * 60
}
