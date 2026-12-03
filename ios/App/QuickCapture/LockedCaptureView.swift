// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI

/// Write-only capture (docs/design-decisions.md, "Quick capture"), as on
/// Android: "New note" from a widget, control or quick action while the
/// journal is locked opens this, not the lock screen. Speaking (on-device)
/// or typing, no tags; saving seals the note to the capture public key,
/// so nobody can read it on this phone until the journal is unlocked, and
/// then it joins the journal marked "added while locked".
struct LockedCaptureView: View {
    let onSeal: (String) throws -> Void
    let onUnlock: () -> Void
    let onDone: () -> Void

    @StateObject private var dictation = Dictation()
    @AppStorage(VoiceSettings.firstKey) private var voiceFirst = true
    @State private var text = ""
    @State private var saved = false
    @State private var failed = false
    @State private var started = false

    var body: some View {
        NavigationStack {
            Form {
                if saved {
                    Text("Note saved and sealed. It joins your journal when you unlock.")
                    Button("Done", action: onDone)
                } else {
                    Section {
                        TextEditor(text: $text).frame(minHeight: 160)
                        DictationControls(dictation: dictation, onSpeak: listen, onType: {})
                    } footer: {
                        Text("Your journal stays locked. The note is sealed the moment you save it, and nobody can read it on this phone, you included, until you unlock. Then it appears in your journal to keep or discard, and you can add tags.")
                    }
                    if failed {
                        Text("The note couldn't be saved. Try again, or unlock your journal.").foregroundStyle(.red)
                        ReportButton(report: Reportable("capture_locked_failed"))
                    }
                    Button("Unlock instead", action: onUnlock)
                }
            }
            .navigationTitle("New note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) }
                if !saved {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .onAppear {
            // The user's default: start listening when new notes start with voice.
            guard !started else { return }
            started = true
            if voiceFirst { listen() }
        }
        .onDisappear { dictation.stop() }
    }

    private func listen() {
        dictation.start { spoken in text = appendSpoken(text, spoken) }
    }

    private func save() {
        dictation.stop()
        do {
            try onSeal(text)
            // The plain text leaves memory with the view.
            text = ""
            saved = true
        } catch {
            failed = true
        }
    }
}
