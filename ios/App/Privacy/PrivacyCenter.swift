// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

// The Privacy Center (docs/design-decisions.md, "Privacy Center entries";
// docs/roadmap.md, I3): every optional feature that could reveal something
// is a toggle here, each a pair of an on-action and an off-action, with a
// card saying what it does, what leaves the phone, who can see it, and how
// to undo it. The iOS MVP has the keyboard protections (design-decisions,
// "Keyboards and voice input"); more join as features arrive.

import SwiftUI
import UIKit
import UserNotifications

/// A Privacy Center toggle: its card, where it's kept, and the pair of
/// actions run when it's turned on or off.
struct PrivacyToggle: Identifiable {
    let id: String
    let title: String
    let does: String
    let leaves: String
    let who: String
    let undo: String
    /// Its state when nothing has been chosen.
    let defaultOn: Bool
    let onAction: () -> Void
    let offAction: () -> Void
}

/// The toggles' states, kept on this device.
struct PrivacySettings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func isOn(_ toggle: PrivacyToggle) -> Bool {
        defaults.object(forKey: "privacy." + toggle.id) as? Bool ?? toggle.defaultOn
    }

    /// Records the choice and runs the toggle's on- or off-action.
    func set(_ toggle: PrivacyToggle, on: Bool) {
        defaults.set(on, forKey: "privacy." + toggle.id)
        on ? toggle.onAction() : toggle.offAction()
    }
}

/// The keyboard protections iOS allows (design-decisions, "Keyboards").
/// Both are opt-in: by default the user's own keyboard is left as it is.
enum KeyboardProtection {
    static let blockKeyboardsKey = "privacy.block_third_party_keyboards"
    static let noAutocorrectKey = "privacy.no_autocorrect"

    /// Whether to allow a keyboard extension (asked by iOS through the app
    /// delegate). Only keyboards are ever refused.
    static func allowsExtension(_ point: UIApplication.ExtensionPointIdentifier, blockKeyboards: Bool) -> Bool {
        !(blockKeyboards && point == .keyboard)
    }

    static let toggles: [PrivacyToggle] = [
        PrivacyToggle(
            id: "block_third_party_keyboards",
            title: "Use only Apple's keyboard in Terpoir",
            does: "Third-party keyboards you've installed can't be used in Terpoir; it always uses Apple's own keyboard. It takes effect the next time Terpoir starts.",
            leaves: "Nothing. With it off, a third-party keyboard sees everything you type in Terpoir, and if you gave it Full Access it can send that elsewhere.",
            who: "With it off: the maker of any third-party keyboard you use here, if it has Full Access.",
            undo: "Turn it off. Your other keyboards work again the next time Terpoir starts. Nothing is kept or deleted either way.",
            defaultOn: false,
            // Read by the app delegate when iOS asks; nothing to create or
            // clean up.
            onAction: {},
            offAction: {}
        ),
        PrivacyToggle(
            id: "no_autocorrect",
            title: "No autocorrect or predictions",
            does: "Turns off autocorrect and the suggestions above the keyboard in Terpoir's fields, so the keyboard doesn't learn new words from your journal.",
            leaves: "Nothing. With it off, Apple's keyboard learns words you type here, and its dictionary can sync to your other devices through iCloud.",
            who: "With it off: your other Apple devices, through the keyboard dictionary.",
            undo: "Turn it off for future typing. Words the keyboard already learned stay until you reset them: Settings > General > Transfer or Reset iPhone > Reset > Reset Keyboard Dictionary.",
            defaultOn: false,
            onAction: {},
            offAction: {}
        ),
    ]
}

/// Asks iOS not to offer third-party keyboards while the toggle is on.
final class TerpoirAppDelegate: NSObject, UIApplicationDelegate {
    // A tapped check-in reminder reaches CheckIns, which opens its session
    // once the journal is open.
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = CheckIns.shared
        // Region events can start the app in the background; the watcher's
        // location manager has to exist to receive them.
        _ = SpotWatch.shared
        SpotWatch.registerCategory()
        // Crash diagnostics from iOS, kept for a report the user can send.
        CrashReports.shared.start()
        QuickActions.apply()
        return true
    }

    /// Quick actions reach the scene's delegate.
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }

    func application(
        _ application: UIApplication,
        shouldAllowExtensionPointIdentifier extensionPointIdentifier: UIApplication.ExtensionPointIdentifier
    ) -> Bool {
        KeyboardProtection.allowsExtension(
            extensionPointIdentifier,
            blockKeyboards: UserDefaults.standard.bool(forKey: KeyboardProtection.blockKeyboardsKey)
        )
    }
}

/// The journal's own toggles (the Privacy Center's Journal group, as on
/// Android).
enum JournalToggles {
    static let symptomsKey = "privacy.targeted_symptoms"

    /// Shows or hides the session editor's targeted symptoms; nothing leaves
    /// the journal. Turned off by hand, it asks whether to keep what was
    /// recorded (hidden) or delete it.
    static let symptoms = PrivacyToggle(
        id: "targeted_symptoms",
        title: "Targeted symptoms",
        does: "Adds a section to each session for symptoms you were hoping to ease, such as sleep or pain, and whether the session helped. This is self-tracking, never medical advice.",
        leaves: "Nothing leaves your phone. Symptoms are stored only in your encrypted journal.",
        who: "No one else. Symptoms are health information, so the section stays hidden until you turn it on.",
        undo: "Turn it off here. Terpoir asks whether to keep what you recorded, hidden, or delete it.",
        defaultOn: false,
        onAction: {},
        offAction: {}
    )
}

struct PrivacyCenterView: View {
    @ObservedObject var repo: JournalRepository
    private let settings = PrivacySettings()
    @State private var states: [String: Bool] = [:]
    @State private var askingSymptomsOff = false
    @State private var error: String?
    @State private var switching: PrivacyPreset?

    var body: some View {
        Form {
            // The status, the presets and "Restore maximum privacy" first.
            Section {
                let current = PrivacyPresets.current(isOn: isOn)
                Text("Preset: \(current?.name ?? "Custom")").font(.headline)
                ForEach(PrivacyPresets.all) { preset in
                    Button(preset.name) { switching = preset }
                        .disabled(current?.id == preset.id)
                }
                Button("Restore maximum privacy") { apply(PrivacyPresets.mostPrivate) }
                    .disabled(current?.id == PrivacyPresets.mostPrivate.id)
            } header: {
                Text("Privacy")
            } footer: {
                Text("A preset sets several toggles at once. Each one below can still be changed on its own.")
            }
            Section {
                Text("Keyboards see everything you type before Terpoir encrypts it. Third-party keyboards can record and send what you type if you gave them Full Access, and Apple's keyboard learns new words, which can sync through iCloud.")
                    .font(.footnote)
            } header: {
                Text("Keyboard")
            }
            ForEach(KeyboardProtection.toggles) { toggle in
                ToggleCard(toggle: toggle, isOn: isOn(toggle)) { on in set(toggle, on) }
            }
            ToggleCard(toggle: VoiceSettings.toggle, isOn: isOn(VoiceSettings.toggle), header: "Voice") { on in
                set(VoiceSettings.toggle, on)
            }
            ToggleCard(toggle: WebLookup.toggle, isOn: isOn(WebLookup.toggle), header: "Catalogs") { on in
                change(WebLookup.toggle, on)
            }
            if isOn(WebLookup.toggle) {
                NavigationLink("Edit lookup sites…") { LookupSitesView(repo: repo) }
            }
            ToggleCard(toggle: InsightsToggle.toggle, isOn: isOn(InsightsToggle.toggle), header: "Insights") { on in
                change(InsightsToggle.toggle, on)
            }
            ToggleCard(toggle: ShowNearby.toggle, isOn: isOn(ShowNearby.toggle), header: "Location") { on in
                set(ShowNearby.toggle, on)
            }
            ToggleCard(toggle: OnlineMap.toggle, isOn: isOn(OnlineMap.toggle)) { on in
                set(OnlineMap.toggle, on)
            }
            if isOn(OnlineMap.toggle) {
                MapProviderSection(repo: repo)
            }
            ToggleCard(toggle: AddressSearch.toggle, isOn: isOn(AddressSearch.toggle)) { on in
                set(AddressSearch.toggle, on)
            }
            ToggleCard(toggle: SpotWatch.notifyToggle, isOn: isOn(SpotWatch.notifyToggle)) { on in
                set(SpotWatch.notifyToggle, on)
            }
            ToggleCard(toggle: SpotWatch.promptsToggle, isOn: isOn(SpotWatch.promptsToggle)) { on in
                set(SpotWatch.promptsToggle, on)
            }
            ToggleCard(toggle: CheckIns.toggle, isOn: isOn(CheckIns.toggle), header: "Notifications") { on in
                set(CheckIns.toggle, on)
            }
            // Alert tiers matter only with "Notify me" on.
            if isOn(SpotWatch.notifyToggle) {
                ToggleCard(toggle: SpotWatch.namesToggle, isOn: isOn(SpotWatch.namesToggle)) { on in
                    set(SpotWatch.namesToggle, on)
                }
                ToggleCard(toggle: SpotWatch.detailsToggle, isOn: isOn(SpotWatch.detailsToggle)) { on in
                    set(SpotWatch.detailsToggle, on)
                }
            }
            ToggleCard(toggle: FolderSync.toggle, isOn: isOn(FolderSync.toggle), header: "Sync and keys") { on in
                set(FolderSync.toggle, on)
            }
            ToggleCard(toggle: QuickActions.toggle, isOn: isOn(QuickActions.toggle), header: "Shortcuts") { on in
                set(QuickActions.toggle, on)
            }
            ToggleCard(toggle: ScreenProtection.toggle, isOn: isOn(ScreenProtection.toggle), header: "Device security") { on in
                set(ScreenProtection.toggle, on)
            }
            ToggleCard(toggle: JournalToggles.symptoms, isOn: isOn(JournalToggles.symptoms), header: "Journal") { on in
                if on { set(JournalToggles.symptoms, true) } else { askingSymptomsOff = true }
            }
            if let error {
                Text(error).foregroundStyle(.red)
            }
        }
        .navigationTitle("Privacy Center")
        .sheet(item: $switching) { preset in
            NavigationStack {
                PresetConfirmation(preset: preset, isOn: isOn) {
                    apply(preset)
                    switching = nil
                }
            }
        }
        .confirmationDialog(
            "Keep the symptoms you've recorded, hidden until you turn this on again, or delete them from every session?",
            isPresented: $askingSymptomsOff,
            titleVisibility: .visible
        ) {
            Button("Keep, hidden") { set(JournalToggles.symptoms, false) }
            Button("Delete", role: .destructive) {
                set(JournalToggles.symptoms, false)
                do {
                    try repo.deleteSymptoms()
                } catch {
                    self.error = "The symptoms couldn't be deleted. Turn it on and off again to retry."
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func isOn(_ toggle: PrivacyToggle) -> Bool { states[toggle.id] ?? settings.isOn(toggle) }

    private func set(_ toggle: PrivacyToggle, _ on: Bool) {
        settings.set(toggle, on: on)
        states[toggle.id] = on
    }

    /// Sets a toggle, with the off-actions that need the journal.
    private func change(_ toggle: PrivacyToggle, _ on: Bool) {
        set(toggle, on)
        guard !on else { return }
        do {
            if toggle.id == WebLookup.toggle.id { try repo.forgetLookupSites() }
            if toggle.id == InsightsToggle.toggle.id { try repo.forgetInsightFeedback() }
        } catch {
            self.error = "Something couldn't be cleaned up. Turn \(toggle.title) on and off again to retry."
        }
    }

    /// Runs every preset toggle's own action for the preset's state,
    /// including toggles already there, so a cleanup interrupted earlier
    /// still finishes; then its extras.
    private func apply(_ preset: PrivacyPreset) {
        for toggle in PrivacyPresets.toggles {
            change(toggle, preset.wants(toggle))
        }
        if preset.id == PrivacyPresets.yolo.id {
            for point in DataPoint.allCases { try? repo.setTracked(point, true) }
            try? repo.setStrainDetail(.terpenes)
        }
    }
}

/// One combined confirmation, as on Android: every toggle a preset turns
/// on or off, with the card of each one it relaxes.
private struct PresetConfirmation: View {
    let preset: PrivacyPreset
    let isOn: (PrivacyToggle) -> Bool
    let onApply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let changes = PrivacyPresets.changes(to: preset, isOn: isOn)
        Form {
            Text(preset.does).font(.footnote)
            if changes.on.isEmpty, changes.off.isEmpty {
                Text("Already set: nothing changes.")
            }
            ForEach(changes.on + changes.off) { toggle in
                let turnsOn = preset.wants(toggle)
                Section(turnsOn ? "Turns on: \(toggle.title)" : "Turns off: \(toggle.title)") {
                    // A relaxed protection shows its whole card first.
                    if turnsOn != toggle.defaultOn {
                        Text(toggle.does).font(.footnote)
                        CardLine(label: "What leaves the phone", text: toggle.leaves)
                        CardLine(label: "Who can see it", text: toggle.who)
                        CardLine(label: "To undo", text: toggle.undo)
                    }
                }
            }
            if !preset.extras.isEmpty {
                Text("Also sets: \(preset.extras.joined(separator: ", "))").font(.footnote)
            }
        }
        .navigationTitle("Switch to \(preset.name)?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Switch", action: onApply) }
        }
    }
}

/// A toggle and its card: what it does always; the rest always while it's
/// on, and on request while it's off.
private struct ToggleCard: View {
    let toggle: PrivacyToggle
    let isOn: Bool
    var header: String?
    let change: (Bool) -> Void
    @State private var expanded = false

    var body: some View {
        Section {
            Toggle(toggle.title, isOn: Binding(get: { isOn }, set: change))
            Text(toggle.does).font(.footnote)
            if isOn || expanded {
                CardLine(label: "What leaves the phone", text: toggle.leaves)
                CardLine(label: "Who can see it", text: toggle.who)
                CardLine(label: "To undo", text: toggle.undo)
            } else {
                Button("What it shares") { expanded = true }
                    .font(.footnote)
            }
        } header: {
            if let header { Text(header) }
        }
    }
}

private struct CardLine: View {
    let label: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(text).font(.footnote)
        }
    }
}
