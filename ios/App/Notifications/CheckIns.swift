// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore
import UserNotifications

/// Follow-up check-ins, as on Android (docs/design-decisions.md, "Follow-up
/// check-ins"): a local reminder after a delay the session's methods suggest.
/// The reminder says only "Quick check-in?" and carries nothing; which
/// session it's for waits in this app's defaults as an opaque ID, removed
/// once it's opened or cancelled. One is pending at a time.
@MainActor
final class CheckIns: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = CheckIns()

    static let key = "privacy.check_ins"
    static let sessionKey = "checkin.session"
    static let requestId = "check-in"

    /// A session whose check-in was tapped, to open once the journal is open.
    @Published var opened: String?

    private let defaults: UserDefaults
    private let center: UNUserNotificationCenter?

    init(defaults: UserDefaults = .standard, center: UNUserNotificationCenter? = .current()) {
        self.defaults = defaults
        self.center = center
    }

    /// The default delay for a session's methods, in minutes (the core's
    /// rule: 90 for edibles and drinks, 45 for tinctures, none for inhaled
    /// or topical use).
    static func defaultMinutes(_ methods: [String]) -> Int? {
        checkInMinutesForMethods(methods: methods).map(Int.init)
    }

    /// When the reminder goes off: `minutes` after the session, or nil when
    /// that time has passed.
    static func fireDate(sessionMs: Int64, minutes: Int, now: Date = Date()) -> Date? {
        let at = Date(timeIntervalSince1970: Double(sessionMs) / 1000).addingTimeInterval(Double(minutes) * 60)
        return at > now ? at : nil
    }

    /// Schedules the check-in for `session`, replacing any pending one. Asks
    /// for notification permission the first time.
    func schedule(session: String, at date: Date) async {
        guard let center else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "Quick check-in?"
        content.body = "Tap to note how it's going."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: Self.requestId, content: content, trigger: trigger))
            defaults.set(session, forKey: Self.sessionKey)
        } catch {}
    }

    /// The toggle's off-action: the waiting reminder, a showing one, and the
    /// stored session ID.
    func cancelAll() {
        center?.removePendingNotificationRequests(withIdentifiers: [Self.requestId])
        center?.removeDeliveredNotifications(withIdentifiers: [Self.requestId])
        defaults.removeObject(forKey: Self.sessionKey)
    }

    /// The reminder was tapped: its session opens once the journal is open.
    func tapped() {
        opened = defaults.string(forKey: Self.sessionKey)
        defaults.removeObject(forKey: Self.sessionKey)
    }

    static let toggle = PrivacyToggle(
        id: "check_ins",
        title: "Follow-up check-ins",
        does: "When you log a session, Terpoir can remind you later to note how it went: about 90 minutes after an edible or drink, 45 after a tincture. You choose per session, and can change the time.",
        leaves: "Nothing leaves the phone. The reminder waits in iOS's scheduler, which knows when it will go off but nothing about the session.",
        who: "The reminder says only \"Quick check-in?\". Anyone who sees your screen sees that, and when.",
        undo: "Turn it off here. Terpoir cancels the waiting reminder and clears it if it's showing.",
        defaultOn: false,
        onAction: {},
        offAction: { Task { @MainActor in CheckIns.shared.cancelAll() } }
    )

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        // The app's one notification delegate: spot alerts and purchase
        // reminders go to the spot watcher.
        let id = response.notification.request.identifier
        guard id == Self.requestId else {
            await MainActor.run { SpotWatch.shared.tapped(id) }
            return
        }
        await MainActor.run { tapped() }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// The one-screen check-in, as on Android: what you feel now, mood after, a
/// rating and a note. Saves to the session; the note joins its notes.
struct CheckInView: View {
    @ObservedObject var repo: JournalRepository
    let session: String
    @Environment(\.dismiss) private var dismiss

    @State private var loaded: SessionData?
    @State private var effects: Set<String> = []
    @State private var moodAfter: UInt8?
    @State private var rating = 0
    @State private var note = ""
    @State private var error: String?
    private let vocab = vocabulary()

    var body: some View {
        Form {
            Text("How's it going? Update what you feel now.")
            if loaded == nil {
                Text("This session is no longer in your journal.").foregroundStyle(.secondary)
            } else {
                Section("Effects") {
                    ForEach(vocab.coreEffects, id: \.self) { effect in
                        Toggle(label(effect), isOn: Binding(
                            get: { effects.contains(effect) },
                            set: { on in if on { effects.insert(effect) } else { effects.remove(effect) } }
                        ))
                    }
                }
                Section("How was it?") {
                    if repo.tracking().shows(.mood) { MoodPicker(title: "Mood after", value: $moodAfter) }
                    Stepper(rating == 0 ? "No rating" : String(repeating: "★", count: rating), value: $rating, in: 0...5)
                        .accessibilityValue(rating == 0 ? "No rating" : "\(rating) of 5")
                }
                Section("A note for later (optional)") {
                    TextEditor(text: $note).frame(minHeight: 100)
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Check-in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(loaded == nil) }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard loaded == nil, let data = repo.session(session) else { return }
        loaded = data
        effects = Set(data.effects.compactMap { item -> String? in
            if case let .builtin(slug) = item.tag { return slug }
            return nil
        })
        moodAfter = data.moodAfter
        rating = Int(data.rating ?? 0)
    }

    private func save() {
        guard var data = loaded else { return }
        let kept = data.effects.filter { item in
            if case let .builtin(slug) = item.tag { return !vocab.coreEffects.contains(slug) }
            return true
        }
        let previous = Dictionary(data.effects.compactMap { item -> (String, Int64)? in
            if case let .builtin(slug) = item.tag { return (slug, item.value) }
            return nil
        }, uniquingKeysWith: { first, _ in first })
        data.effects = kept + vocab.coreEffects.filter(effects.contains).map {
            TagIntensity(tag: .builtin(slug: $0), value: previous[$0] ?? 3)
        }
        data.moodAfter = moodAfter
        data.rating = rating == 0 ? nil : UInt8(rating)
        do {
            try repo.saveSession(id: session, data)
            let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                let now = Date()
                try repo.saveNote(id: nil, SnippetData(
                    session: session,
                    at: LocalTimeData(unixMs: Int64(now.timeIntervalSince1970 * 1000), utcOffsetMin: Int16(TimeZone.current.secondsFromGMT(for: now) / 60)),
                    text: text, tags: []
                ))
            }
            dismiss()
        } catch {
            self.error = "The check-in couldn't be saved. Try again."
        }
    }
}
