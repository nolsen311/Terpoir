// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import LocalAuthentication
import SwiftUI
import TerpoirCore
import UIKit

/// The app's top level: first-run setup, the lock screen, or the journal.
/// The journal locks by the auto-lock choice after the app leaves the
/// screen (AutoLock.swift), and at once if the phone locks while it runs;
/// nothing of it shows in the app switcher or a screen recording.
struct RootView: View {
    @StateObject private var session = JournalSession()
    /// "New note" or "New entry" from a widget, control or quick action.
    @ObservedObject private var capture = CaptureRequests.shared
    @Environment(\.scenePhase) private var phase
    private let flags = OnboardingFlags()

    /// The new journal's recovery key, in memory until it's backed up.
    @State private var recoveryKey: String?
    @State private var error: String?
    /// A report offered under `error`, for failures the user can't fix.
    @State private var report: Reportable?
    /// Bumped when a flag changes, so the step is worked out again.
    @State private var flagChanges = 0
    @State private var captured = UIScreen.main.isCaptured
    @AppStorage(ScreenProtection.key) private var screenProtection = true
    @State private var restoring = false
    /// When the app went to the background, on AutoLockPolicy's clock.
    @State private var backgroundedAt: UInt64?
    private let lockSettings = LockSettings()

    var body: some View {
        ZStack {
            content
            // The app switcher is always covered; recording, mirroring and
            // AirPlay only while "Screen protection" is on (the default).
            if phase != .active || (captured && screenProtection) {
                PrivacyCover()
            }
        }
        .onChange(of: phase) { _, newPhase in
            let policy = AutoLockPolicy(timeout: lockSettings.timeout)
            switch newPhase {
            case .background:
                if policy.lockOnBackground {
                    session.lock()
                } else if backgroundedAt == nil {
                    backgroundedAt = AutoLockPolicy.now()
                }
            case .active:
                if policy.lockOnReturn(backgroundedAt: backgroundedAt, now: AutoLockPolicy.now(), deviceLocked: false) {
                    session.lock()
                }
                backgroundedAt = nil
            default:
                break
            }
        }
        // The phone locking while the app runs locks the journal at once.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            session.lock()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            captured = UIScreen.main.isCaptured
        }
    }

    @ViewBuilder
    private var content: some View {
        let _ = flagChanges
        switch onboardingStep(hasJournal: session.hasJournal, ageGatePassed: flags.ageGatePassed, backupPending: flags.backupPending) {
        case .age:
            AgeView {
                flags.ageGatePassed = true
                flagChanges += 1
            }
        case .create where restoring:
            RestoreView(onRestore: restore, report: report) { restoring = false }
        case .create:
            CreateView(onCreate: create, onRestore: { error = nil; report = nil; restoring = true }, error: error, report: report)
        case .backup where session.isUnlocked:
            BackupView(recoveryKey: recoveryKey, check: session.checkRecoveryKey) {
                flags.backupPending = false
                recoveryKey = nil
                flagChanges += 1
            }
        case .backup, .done:
            if case let .unlocked(journal) = session.state {
                JournalHome(journal: journal, onLock: session.lock, masterWrappedByRecovery: session.masterWrappedByRecovery)
            } else if capture.pending == .note, session.captureReady {
                // "New note" while locked: written without unlocking, sealed.
                LockedCaptureView(
                    onSeal: { try session.seal($0) },
                    onUnlock: { capture.pending = .note; unlock() },
                    onDone: { capture.pending = nil }
                )
            } else {
                LockView(error: error, report: report, onUnlock: unlock)
            }
        }
    }

    private func create() {
        error = nil
        report = nil
        do {
            recoveryKey = try session.create(protection: .userPresence)
            flags.backupPending = true
            flagChanges += 1
        } catch MasterKeyVault.VaultError.noPasscode {
            session.reset()
            error = "Set up a passcode on this iPhone first. Terpoir uses it to protect your journal."
        } catch {
            session.reset()
            self.error = "The journal couldn't be created. Nothing was kept; try again."
            report = Reportable("journal_create_failed", error: error)
        }
    }

    /// Restores from an export; returns why it failed, or nil.
    private func restore(recoveryKey: String, archive: ExportArchive) -> String? {
        do {
            _ = try session.restore(recoveryKey: recoveryKey, archive: archive, protection: .userPresence)
            // The user has the recovery key: they just typed it.
            flags.backupPending = false
            restoring = false
            flagChanges += 1
            return nil
        } catch JournalSession.RestoreError.newerAppNeeded {
            return "This was made by a newer version of Terpoir. Update the app, then try again. Nothing was changed."
        } catch CoreError.RecoveryKeyLength, CoreError.RecoveryKeyCharacter, CoreError.RecoveryKeyChecksum {
            return "That doesn't look like a whole recovery key. Check your copy for a typo."
        } catch CoreError.WrongKey {
            return "That recovery key doesn't open this export."
        } catch MasterKeyVault.VaultError.noPasscode {
            return "Set up a passcode on this iPhone first. Terpoir uses it to protect your journal."
        } catch {
            report = Reportable("restore_failed", error: error)
            return "The journal couldn't be restored. Nothing was kept; try again."
        }
    }

    private func unlock() {
        error = nil
        report = nil
        let context = LAContext()
        context.localizedReason = "Unlock your journal"
        Task {
            do {
                try await session.unlock(context: context)
            } catch {
                self.error = "The journal couldn't be opened. Nothing was changed; try again."
                report = Reportable("unlock_failed", error: error)
            }
        }
    }
}

/// What the about screen will show.
enum AppInfo {
    static var coreLine: String { "Core \(coreVersion())" }
}
