// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI

/// "Screen protection" (Device security, on by default), as on Android:
/// iOS can't block screenshots, so the journal is covered while the screen
/// is recorded, mirrored or AirPlayed. The app switcher is always covered.
enum ScreenProtection {
    static let key = "privacy.screen_protection"

    static let toggle = PrivacyToggle(
        id: "screen_protection",
        title: "Screen protection",
        does: "Covers Terpoir while your screen is being recorded, mirrored or AirPlayed. iOS doesn't let apps block screenshots. Terpoir is always hidden in the app switcher.",
        leaves: "When off, screen recordings of Terpoir are saved to your Photos, and from there to any cloud backup it syncs with.",
        who: "When off, anyone you mirror or AirPlay your screen to sees your journal, and so does any app recording your screen.",
        undo: "Turn it back on here. Recordings already made stay in Photos until you delete them.",
        defaultOn: true,
        onAction: {},
        offAction: {}
    )
}

/// A preset: a set of toggle states (docs/design-decisions.md, "Presets
/// and YOLO Mode"). Its listed toggles are relaxed; every other one is at
/// its most private state, which is its default. Presets never replace a
/// toggle: each stays changeable on its own, and its card is shown before
/// it's relaxed.
struct PrivacyPreset: Identifiable {
    let id: String
    let name: String
    let does: String
    /// The toggles it relaxes, by ID.
    let relaxed: Set<String>
    /// What it also sets that isn't a privacy toggle (shown as "Also sets").
    let extras: [String]

    /// The state it wants for `toggle`.
    func wants(_ toggle: PrivacyToggle) -> Bool {
        relaxed.contains(toggle.id) ? !toggle.defaultOn : toggle.defaultOn
    }
}

@MainActor
enum PrivacyPresets {
    static let mostPrivate = PrivacyPreset(
        id: "most_private",
        name: "Most private",
        does: "Every protection on and every optional feature off. This is the default.",
        relaxed: [],
        extras: []
    )

    /// YOLO Mode, as Android's (maintainer, 2026-10-12 and 2026-10-16),
    /// with the toggles iOS has: "Notify me" stays the user's own choice,
    /// and keyboard, voice and sync don't change. The widget and controls
    /// have no toggle on iOS (the gallery is the opt-in).
    static let yolo = PrivacyPreset(
        id: "yolo",
        name: "YOLO Mode",
        does: "Turns on the conveniences that lean on your phone's platform: insights, the nearby-spot banner, the online map, address search, purchase reminders, spot names and details in alerts, follow-up check-ins and looking up strains on the web, and turns screen protection off. \"Notify me\" stays your own choice, and keyboard, voice and sync settings don't change. Some lines hold in every mode: no phone backups of your journal, no cloud model reading it, no analytics, and no Terpoir server.",
        relaxed: [
            InsightsToggle.toggle.id, ShowNearby.toggle.id, OnlineMap.toggle.id, AddressSearch.toggle.id,
            SpotWatch.promptsToggle.id, SpotWatch.namesToggle.id, SpotWatch.detailsToggle.id,
            CheckIns.toggle.id, WebLookup.toggle.id, ScreenProtection.toggle.id,
        ],
        extras: ["everything shown in What I track", "strain detail: Terpenes"]
    )

    static let all = [mostPrivate, yolo]

    /// The toggles presets set. Keyboard and voice keep the user's choice,
    /// as do targeted symptoms (turning them off asks whether to delete
    /// what was recorded) and folder sync (off forgets the folder).
    static var toggles: [PrivacyToggle] {
        [
            InsightsToggle.toggle, ShowNearby.toggle, OnlineMap.toggle, AddressSearch.toggle,
            SpotWatch.notifyToggle, SpotWatch.promptsToggle, SpotWatch.namesToggle, SpotWatch.detailsToggle,
            CheckIns.toggle, WebLookup.toggle, QuickActions.toggle, ScreenProtection.toggle,
        ]
    }

    /// The preset the toggles match, if any ("Custom" otherwise).
    static func current(isOn: (PrivacyToggle) -> Bool) -> PrivacyPreset? {
        all.first { preset in toggles.allSatisfy { isOn($0) == preset.wants($0) } }
    }

    /// What switching to `preset` changes: toggles it turns on, then off.
    static func changes(to preset: PrivacyPreset, isOn: (PrivacyToggle) -> Bool) -> (on: [PrivacyToggle], off: [PrivacyToggle]) {
        let changing = toggles.filter { isOn($0) != preset.wants($0) }
        return (changing.filter { preset.wants($0) }, changing.filter { !preset.wants($0) })
    }
}
