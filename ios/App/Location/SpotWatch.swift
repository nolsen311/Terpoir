// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import CoreLocation
import SwiftUI
import TerpoirCore
import UserNotifications

/// A region to watch: an opaque ID ("s0" for "Notify me", "p0" for a
/// purchase reminder), never a record ID or a name.
struct WatchedRegion: Equatable {
    let id: String
    let latE7: Int32
    let lonE7: Int32
    let radiusM: UInt32
}

/// "Notify me at my spots" and "Purchase reminders" on iOS, as on Android
/// (docs/design-decisions.md, "Notify me" and "Purchase prompts"), with
/// Core Location region monitoring: iOS watches at most 20 regions for an
/// app, so the nearest 20 are registered each time the journal opens and
/// after edits (the coordinates are only readable then). Nothing else
/// about a spot leaves the journal; region IDs are opaque.
///
/// - A "Notify me" region schedules "Did you hit a spot?" 3 minutes after
///   entering, cancelled on leaving, so driving past doesn't alert; at most
///   one alert every 4 hours, whichever spot.
/// - A purchase region keeps the time of entering (in this app's defaults,
///   with its opaque ID) until leaving; leaving after 3 minutes prompts
///   "Quick log?", at most once a day per region.
@MainActor
final class SpotWatch: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = SpotWatch()

    static let notifyKey = "privacy.notify_spots"
    static let namesKey = "privacy.alert_names"
    static let detailsKey = "privacy.alert_details"
    static let alertCategory = "spot-alert"
    static let promptsKey = "privacy.purchase_prompts"
    static let alertId = "spot-alert"
    static let promptId = "purchase-prompt"
    /// iOS's limit for one app.
    static let regionLimit = 20
    static let minRadiusM: UInt32 = 100
    static let dwell: TimeInterval = 3 * 60
    static let quietPeriod: TimeInterval = 4 * 60 * 60

    private static let quietUntilKey = "spotwatch.quiet_until"
    private static let quietBeforeKey = "spotwatch.quiet_before"
    private static let enteredPrefix = "spotwatch.entered."
    private static let promptedDayKey = "spotwatch.prompted_day"
    private static let promptedKey = "spotwatch.prompted"

    /// An alert was tapped: the journal shows which saved spot is near.
    @Published var alertTapped = false
    /// A purchase reminder (or "Log a purchase") was tapped: open Products.
    @Published var openPurchases = false

    private let manager = CLLocationManager()
    private let defaults: UserDefaults
    private let center: UNUserNotificationCenter?

    private let cache: AlertCache

    init(defaults: UserDefaults = .standard, center: UNUserNotificationCenter? = .current(), cache: AlertCache = .shared) {
        self.defaults = defaults
        self.center = center
        self.cache = cache
        super.init()
        manager.delegate = self
    }

    var notifyOn: Bool { defaults.bool(forKey: Self.notifyKey) }
    var tier: AlertTier {
        AlertTier.from(names: defaults.bool(forKey: Self.namesKey), details: defaults.bool(forKey: Self.detailsKey))
    }
    var promptsOn: Bool { defaults.bool(forKey: Self.promptsKey) }

    /// Whether iOS lets Terpoir watch regions while it isn't open.
    var canWatch: Bool {
        manager.authorizationStatus == .authorizedAlways && CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
    }

    // MARK: Registering

    /// The regions to watch: purchase reminders and "Notify me" spots (the
    /// core's order, most sessions first), nearest first when there's a
    /// fix, at most `limit`.
    static func choose(
        alerts: [SpotAlert], prompts: [PromptFence], near: CurrentLocation.Fix?, limit: Int = regionLimit
    ) -> [WatchedRegion] {
        let promptRegions = prompts.enumerated().map {
            WatchedRegion(id: "p\($0.offset)", latE7: $0.element.latE7, lonE7: $0.element.lonE7, radiusM: $0.element.radiusM)
        }
        let alertRegions = alerts.enumerated().map {
            WatchedRegion(id: "s\($0.offset)", latE7: $0.element.latE7, lonE7: $0.element.lonE7, radiusM: $0.element.radiusM)
        }
        var all = promptRegions + alertRegions
        if let near {
            let here = CLLocation(latitude: Double(near.latE7) / 1e7, longitude: Double(near.lonE7) / 1e7)
            func distance(_ r: WatchedRegion) -> Double {
                here.distance(from: CLLocation(latitude: Double(r.latE7) / 1e7, longitude: Double(r.lonE7) / 1e7))
            }
            all.sort { distance($0) < distance($1) }
        }
        return Array(all.prefix(limit))
    }

    /// Replaces what iOS watches with what's on now; called with the journal
    /// open. Turned-off features contribute nothing.
    func refresh(repo: JournalRepository, near: CurrentLocation.Fix?) {
        let alerts = notifyOn ? repo.spotAlerts() : []
        let prompts = promptsOn ? repo.purchasePromptFences() : []
        guard canWatch else {
            stop { _ in true }
            return
        }
        let chosen = Self.choose(alerts: alerts, prompts: prompts, near: near)
        // What the tier lets an alert say about each watched spot, by its
        // opaque ID; nothing at the discreet tier.
        let tier = self.tier
        if tier > .discreet {
            var spots: [String: CachedSpot] = [:]
            for (index, alert) in alerts.enumerated() where chosen.contains(where: { $0.id == "s\(index)" }) {
                spots["s\(index)"] = CachedSpot(alert, tier: tier)
            }
            cache.write(spots)
        } else {
            cache.delete()
        }
        stop { _ in true }
        for region in chosen {
            let radius = min(Double(max(region.radiusM, Self.minRadiusM)), manager.maximumRegionMonitoringDistance)
            let watched = CLCircularRegion(
                center: CLLocationCoordinate2D(latitude: Double(region.latE7) / 1e7, longitude: Double(region.lonE7) / 1e7),
                radius: radius,
                identifier: region.id
            )
            watched.notifyOnEntry = true
            watched.notifyOnExit = true
            manager.startMonitoring(for: watched)
        }
    }

    private func stop(_ which: (String) -> Bool) {
        for region in manager.monitoredRegions where which(region.identifier) {
            manager.stopMonitoring(for: region)
        }
    }

    /// Asks for what watching needs, one at a time: location while open,
    /// then always, then notifications.
    func askPermissions() async {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            try? await Task.sleep(for: .seconds(1))
        }
        if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
        _ = try? await center?.requestAuthorization(options: [.alert, .sound])
    }

    // MARK: Off-actions

    /// "Notify me" off: its regions, a waiting or showing alert, and the
    /// quiet period.
    func notifyOff() {
        stop { $0.hasPrefix("s") }
        center?.removePendingNotificationRequests(withIdentifiers: [Self.alertId])
        center?.removeDeliveredNotifications(withIdentifiers: [Self.alertId])
        cache.delete()
        defaults.removeObject(forKey: Self.quietUntilKey)
        defaults.removeObject(forKey: Self.quietBeforeKey)
    }

    /// Purchase reminders off: their regions and every pending state.
    func promptsOff() {
        stop { $0.hasPrefix("p") }
        center?.removeDeliveredNotifications(withIdentifiers: [Self.promptId])
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.enteredPrefix) {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: Self.promptedDayKey)
        defaults.removeObject(forKey: Self.promptedKey)
    }

    // MARK: Region events (iOS may start the app in the background for them)

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in entered(id, at: Date()) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in left(id, at: Date()) }
    }

    func entered(_ id: String, at now: Date) {
        if id.hasPrefix("s"), notifyOn {
            let quietUntil = defaults.double(forKey: Self.quietUntilKey)
            guard now.timeIntervalSince1970 >= quietUntil else { return }
            let fires = now.addingTimeInterval(Self.dwell)
            defaults.set(quietUntil, forKey: Self.quietBeforeKey)
            defaults.set(fires.addingTimeInterval(Self.quietPeriod).timeIntervalSince1970, forKey: Self.quietUntilKey)
            let text = alertText(cache.read()[id], tier: tier)
            post(Self.alertId, title: text.title, body: text.body, after: Self.dwell, category: Self.alertCategory)
        } else if id.hasPrefix("p"), promptsOn {
            defaults.set(now.timeIntervalSince1970, forKey: Self.enteredPrefix + id)
        }
    }

    func left(_ id: String, at now: Date) {
        if id.hasPrefix("s") {
            // Left before the stop counted: no alert, and the quiet period
            // it started is taken back.
            let quietUntil = defaults.double(forKey: Self.quietUntilKey)
            if now.timeIntervalSince1970 < quietUntil - Self.quietPeriod {
                center?.removePendingNotificationRequests(withIdentifiers: [Self.alertId])
                defaults.set(defaults.double(forKey: Self.quietBeforeKey), forKey: Self.quietUntilKey)
            }
        } else if id.hasPrefix("p") {
            let key = Self.enteredPrefix + id
            let since = defaults.double(forKey: key)
            defaults.removeObject(forKey: key)
            guard promptsOn, since > 0, now.timeIntervalSince1970 - since >= Self.dwell else { return }
            guard markPrompted(id, on: now) else { return }
            post(Self.promptId, title: "Quick log?", body: "Tap to scan the receipt.", after: nil)
        }
    }

    /// Records a prompt for `id` today; false if it already had one. Only
    /// today's opaque IDs are kept.
    private func markPrompted(_ id: String, on now: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        var today = defaults.double(forKey: Self.promptedDayKey) == day ? (defaults.stringArray(forKey: Self.promptedKey) ?? []) : []
        guard !today.contains(id) else { return false }
        today.append(id)
        defaults.set(day, forKey: Self.promptedDayKey)
        defaults.set(today, forKey: Self.promptedKey)
        return true
    }

    /// Posts a notification. Purchase reminders are the same discreet text
    /// at every tier; alerts use their category, whose hidden-preview text
    /// is the discreet one.
    private func post(_ id: String, title: String, body: String, after: TimeInterval?, category: String? = nil) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let category { content.categoryIdentifier = category }
        let trigger = after.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// A tapped notification, from the app's notification delegate.
    func tapped(_ id: String) {
        if id == Self.alertId { alertTapped = true }
        if id == Self.promptId { openPurchases = true }
    }

    /// The alert category: with previews hidden ("When Unlocked" or
    /// "Never" in iOS's notification settings for Terpoir), iOS shows
    /// "Did you hit a spot?" instead of a name. Registered at launch.
    static func registerCategory() {
        let category = UNNotificationCategory(
            identifier: alertCategory, actions: [], intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "Did you hit a spot?", options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// A tier toggle went off: the cache keeps only what's still shown.
    func tierLowered() {
        cache.narrow(to: tier)
    }

    // MARK: Toggles

    private static let previewsNote = "On the lock screen, the name shows too unless Show Previews for Terpoir is \"When Unlocked\" or \"Never\" (Settings > Notifications > Terpoir); iOS then shows \"Did you hit a spot?\" instead."

    static let namesToggle = PrivacyToggle(
        id: "alert_names",
        title: "Spot names in alerts",
        does: "\"Notify me\" alerts say which spot you're at, like \"You're at Spot 3\", instead of \"Did you hit a spot?\".",
        leaves: "Nothing leaves the phone. To show a name while the journal is locked, Terpoir keeps a small list of your spots' names outside the encrypted journal, on this phone only and never in backups.",
        who: "Anyone who sees your unlocked screen, connected watches, notification history, and Apple's notification summaries. " + previewsNote,
        undo: "Turn it off here. The names are deleted from that list, and alerts go back to \"Did you hit a spot?\" unless details are on.",
        defaultOn: false,
        onAction: {},
        offAction: { Task { @MainActor in SpotWatch.shared.tierLowered() } }
    )

    static let detailsToggle = PrivacyToggle(
        id: "alert_details",
        title: "Details in alerts",
        does: "\"Notify me\" alerts show the spot's name and how your sessions there went: the average rating, how many sessions, and the last product.",
        leaves: "Nothing leaves the phone. Those details join the names in the small list kept outside the encrypted journal, on this phone only and never in backups.",
        who: "The same as for names: anyone who sees your unlocked screen, connected watches, notification history and Apple's summaries. " + previewsNote,
        undo: "Turn it off here. The details are deleted from that list; names stay only if \"Spot names in alerts\" is on.",
        defaultOn: false,
        onAction: {},
        offAction: { Task { @MainActor in SpotWatch.shared.tierLowered() } }
    )

    static let notifyToggle = PrivacyToggle(
        id: "notify_spots",
        title: "Notify me at my spots",
        does: "When you stop for a few minutes at a saved spot, Terpoir asks \"Did you hit a spot?\", at most once every 4 hours. It works even when the app is closed, so it needs location \"Always\" and notifications.",
        leaves: "Nothing leaves your phone. iOS's location service holds the coordinates of up to 20 of your spots, the nearest, so it can tell Terpoir when you arrive; it gets no names, purposes or sessions.",
        who: "The alert says only \"Did you hit a spot?\", never which spot. Anyone who sees your screen sees that, and when.",
        undo: "Turn it off here. Terpoir stops iOS watching those places, cancels a waiting alert and clears a showing one. You can also take away \"Always\" in Settings > Privacy & Security > Location Services.",
        defaultOn: false,
        onAction: { Task { @MainActor in await SpotWatch.shared.askPermissions() } },
        offAction: { Task { @MainActor in SpotWatch.shared.notifyOff() } }
    )

    static let promptsToggle = PrivacyToggle(
        id: "purchase_prompts",
        title: "Purchase reminders",
        does: "On a Re-up Spot with a location, you can choose \"Remind me to log purchases here\". When you leave after a few minutes there, Terpoir asks \"Quick log?\", at most once a day. It works even when the app is closed, so it needs location \"Always\" and notifications.",
        leaves: "Nothing leaves your phone. iOS's location service holds the coordinates of the spots you chose. While you're inside one, Terpoir keeps only when you arrived, under an ID that isn't the spot's, until you leave.",
        who: "The reminder says only \"Quick log?\", never the shop. Anyone who sees your screen sees that, and when.",
        undo: "Turn it off here. Terpoir stops iOS watching those places and forgets any arrival time. You can also take away \"Always\" in Settings > Privacy & Security > Location Services.",
        defaultOn: false,
        onAction: { Task { @MainActor in await SpotWatch.shared.askPermissions() } },
        offAction: { Task { @MainActor in SpotWatch.shared.promptsOff() } }
    )
}
