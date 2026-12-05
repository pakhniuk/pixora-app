import BackgroundTasks
import Photos
import UIKit
import UserNotifications

/// Looks for new similar photos while Pixora is closed and says so in one quiet notification,
/// so people come back when there is something to sort rather than only when they remember.
/// iOS picks the moment, usually while the iPhone charges. Only photos stored on the iPhone are
/// read, nothing leaves the device, and nothing is decided or deleted: new groups wait on Home.
@MainActor enum NewPhotoCheck {
    /// Matches `BGTaskSchedulerPermittedIdentifiers` in Info.plist, which is built from the same
    /// bundle identifier, so the simulator and device builds each register their own.
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "pixora") + ".new-photos" }
    /// The person's choice in Settings or on Home's card. Off until they turn it on.
    static let enabledKey = "newPhotoAlerts"
    /// Set once the person has answered Home's card, either way.
    static let answeredKey = "newPhotoAlertsAnswered"
    /// New similar photos found since the person last opened Pixora or was told.
    static let unnotifiedKey = "newPhotoUnnotified"
    static let lastNotifiedKey = "newPhotoLastNotified"
    /// Fewer new photos are not worth interrupting someone for; they add up until the next check.
    nonisolated static let minimum = 5
    /// At most one notification a day, even if iOS runs the check more often.
    nonisolated static let spacing: TimeInterval = 20 * 3600
    /// How long iOS should wait before the next check, at the earliest.
    static let interval: TimeInterval = 6 * 3600

    struct Note: Equatable {
        let title: String
        let body: String
    }

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// New photos that landed in a similar group still waiting for review. Clean-up sections,
    /// lone photos and decided groups do not count: there is nothing new to choose in them.
    nonisolated static func newSimilar(in groups: [PhotoGroup], newIDs: Set<String>) -> Int {
        groups.filter(\.needsReview).reduce(0) { total, group in
            total + group.shots.filter { newIDs.contains($0.id) }.count
        }
    }

    nonisolated static func note(photos: Int) -> Note {
        Note(
            title: "\(photos.formatted()) new similar \(photos == 1 ? "photo" : "photos")",
            body: "Keep the best of each group. Nothing is deleted until you confirm.")
    }

    nonisolated static func shouldNotify(unnotified: Int, lastNotified: Date?, now: Date) -> Bool {
        guard unnotified >= minimum else { return false }
        guard let lastNotified else { return true }
        return now.timeIntervalSince(lastNotified) >= spacing
    }

    /// Called once at launch, before the app finishes launching, as iOS requires.
    static func register(store: LibraryStore) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                guard let task = task as? BGProcessingTask else { return task.setTaskCompleted(success: false) }
                handle(task, store: store)
            }
        }
    }

    /// Asks iOS for the next check. Only while the person has it on and has scanned before.
    static func schedule(store: LibraryStore) {
        guard enabled, !store.scanned.isEmpty else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        // Reading and analysing photos is real work, so it waits for the charger.
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = false
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGProcessingTask, store: LibraryStore) {
        let work = Task { @MainActor in
            _ = await run(store: store)
            schedule(store: store)
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = {
            // The scan keeps every photo read so far, so the next check continues from there.
            MainActor.assumeIsolated {
                store.cancelScan()
                work.cancel()
            }
        }
    }

    /// Reads new photos and notifies when enough new similar ones have added up. Returns how many
    /// new similar photos this check found, or nil when it could not run. `force` skips the daily
    /// limit, for the developer tools.
    @discardableResult static func run(store: LibraryStore, now: Date = Date(), force: Bool = false) async -> Int? {
        guard enabled || force, let newIDs = await store.checkNewPhotos() else { return nil }
        let found = newSimilar(in: store.groups, newIDs: newIDs)
        let defaults = UserDefaults.standard
        let unnotified = defaults.integer(forKey: unnotifiedKey) + found
        defaults.set(unnotified, forKey: unnotifiedKey)
        let last = force ? nil : defaults.object(forKey: lastNotifiedKey) as? Date
        guard shouldNotify(unnotified: unnotified, lastNotified: last, now: now) else { return found }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized else { return found }
        let note = note(photos: unnotified)
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        // No sound and no lit screen: the check often runs at night.
        content.interruptionLevel = .passive
        content.threadIdentifier = "new-photos"
        // The same identifier replaces an older note rather than stacking them.
        let request = UNNotificationRequest(identifier: "new-photos", content: content, trigger: nil)
        if (try? await UNUserNotificationCenter.current().add(request)) != nil {
            defaults.set(0, forKey: unnotifiedKey)
            defaults.set(now, forKey: lastNotifiedKey)
        }
        return found
    }

    /// Asks iOS for permission. The person turns it on from Home's card or Settings, never at launch.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert])) ?? false
        if !granted {
            // Asked before and refused: only iPhone Settings can change that.
            return await center.notificationSettings().authorizationStatus == .authorized
        }
        return true
    }

    /// Asks for permission and, once granted, starts checking. False when notifications are off.
    static func turnOn(store: LibraryStore) async -> Bool {
        UserDefaults.standard.set(true, forKey: answeredKey)
        let granted = await requestPermission()
        UserDefaults.standard.set(granted, forKey: enabledKey)
        schedule(store: store)
        return granted
    }

    static func turnOff(store: LibraryStore) {
        UserDefaults.standard.set(false, forKey: enabledKey)
        schedule(store: store)
    }

    /// The person is looking at Home, so earlier news is no longer news.
    static func opened() {
        UserDefaults.standard.set(0, forKey: unnotifiedKey)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["new-photos"])
    }
}
