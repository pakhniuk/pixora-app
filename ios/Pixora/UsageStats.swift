import Foundation
import TelemetryDeck

/// A few numbers about how the beta is used, kept on this iPhone and, only with the person's
/// consent, sent to TelemetryDeck: that Pixora was used that day, how many scans the person
/// finished, how many similar groups they decided (and whether with Keep all), how many photos
/// were deleted, and once, how many minutes passed from the first scan to the first deletion.
/// Never photos, file names, Photos identifiers or places. They answer the beta's exit criteria:
/// how many people come back, finish their first group, and how soon they delete.
@MainActor enum UsageStats {
    static let sharingKey = "usageSharing"
    static let answeredKey = "usageSharingAnswered"
    static let scansKey = "usageScans"
    static let deletedKey = "usageDeleted"
    static let decidedKey = "usageGroupsDecided"
    static let keepAllKey = "usageKeepAll"
    static let firstScanKey = "usageFirstScanAt"
    static let firstDeletionKey = "usageFirstDeletionCounted"
    static let minutesKey = "usageMinutesToFirstDeletion"
    static let lastSentKey = "usageLastSentDay"
    /// The one signal Pixora sends. TelemetryDeck counts unique users per day from it.
    static let signal = "Pixora.daily"

    struct Summary: Equatable {
        let scans: Int
        let photosDeleted: Int
        var groupsDecided = 0
        var keepAll = 0
        /// Sent once, with the first deletion after the first scan.
        var minutesToFirstDeletion: Int? = nil

        var hasActivity: Bool {
            scans > 0 || photosDeleted > 0 || groupsDecided > 0 || keepAll > 0 || minutesToFirstDeletion != nil
        }
    }

    /// Set at build time (`TELEMETRYDECK_APP_ID` in the project generator). Not a secret: it only
    /// allows sending signals. Without it no sharing is offered at all.
    static var appID: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "TelemetryDeckAppID") as? String ?? ""
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var available: Bool { isAppID(appID) }

    /// An unset build setting leaves an empty string, so only a real ID turns sharing on.
    nonisolated static func isAppID(_ value: String) -> Bool { UUID(uuidString: value) != nil }
    static var sharing: Bool { available && UserDefaults.standard.bool(forKey: sharingKey) }

    /// What to send, if anything: one signal on each day Pixora is used, and one after each
    /// finished scan or deletion, so nothing waits for a next day that may never come.
    nonisolated static func due(scans: Int, deleted: Int, lastSentDay: String?, today: String) -> Summary? {
        due(Summary(scans: scans, photosDeleted: deleted), lastSentDay: lastSentDay, today: today)
    }

    nonisolated static func due(_ summary: Summary, lastSentDay: String?, today: String) -> Summary? {
        summary.hasActivity || lastSentDay != today ? summary : nil
    }

    nonisolated static func parameters(_ summary: Summary) -> [String: String] {
        var parameters = [
            "scans": String(summary.scans), "photosDeleted": String(summary.photosDeleted),
            "groupsDecided": String(summary.groupsDecided), "keepAll": String(summary.keepAll),
        ]
        if let minutes = summary.minutesToFirstDeletion { parameters["minutesToFirstDeletion"] = String(minutes) }
        return parameters
    }

    nonisolated static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A scan the person started finished, paused ones included. Background checks do not count.
    static func scanFinished(now: Date = Date(), defaults: UserDefaults = .standard) {
        guard counting(defaults) else { return }
        defaults.set(defaults.integer(forKey: scansKey) + 1, forKey: scansKey)
        if defaults.object(forKey: firstScanKey) == nil {
            defaults.set(now.timeIntervalSince1970, forKey: firstScanKey)
        }
        if defaults == .standard { flush() }
    }

    /// Real photos deleted through Photos. Demo deletions do not count.
    static func deleted(_ photos: Int, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard photos > 0, counting(defaults) else { return }
        defaults.set(defaults.integer(forKey: deletedKey) + photos, forKey: deletedKey)
        // How long the first clean-up took to reach a deletion, counted once per install.
        if !defaults.bool(forKey: firstDeletionKey), defaults.object(forKey: firstScanKey) != nil {
            let first = Date(timeIntervalSince1970: defaults.double(forKey: firstScanKey))
            defaults.set(max(0, Int(now.timeIntervalSince(first) / 60)), forKey: minutesKey)
            defaults.set(true, forKey: firstDeletionKey)
        }
        if defaults == .standard { flush() }
    }

    /// Similar groups of the person's own photos decided, one at a time or all at once with Keep
    /// all. Demo groups do not count. Sent with the day's signal rather than on its own.
    static func decided(_ groups: Int, keepAll: Bool = false, defaults: UserDefaults = .standard) {
        guard groups > 0, counting(defaults) else { return }
        defaults.set(defaults.integer(forKey: decidedKey) + groups, forKey: decidedKey)
        if keepAll { defaults.set(defaults.integer(forKey: keepAllKey) + 1, forKey: keepAllKey) }
    }

    /// Counted until the person answers, so the first scan is not lost; never after a No.
    private static func counting(_ defaults: UserDefaults) -> Bool {
        !defaults.bool(forKey: answeredKey) || defaults.bool(forKey: sharingKey)
    }

    /// The summary that would be sent now, and the counters reset once it is handed over.
    /// `force` sends even if today's signal went already, for the moment the person says yes.
    static func takeSummary(now: Date = Date(), force: Bool = false, defaults: UserDefaults = .standard)
        -> Summary?
    {
        let today = dayKey(now)
        let counted = Summary(
            scans: defaults.integer(forKey: scansKey), photosDeleted: defaults.integer(forKey: deletedKey),
            groupsDecided: defaults.integer(forKey: decidedKey), keepAll: defaults.integer(forKey: keepAllKey),
            minutesToFirstDeletion: defaults.object(forKey: minutesKey) as? Int)
        guard let summary = due(counted, lastSentDay: force ? nil : defaults.string(forKey: lastSentKey), today: today)
        else { return nil }
        resetCounters(defaults)
        defaults.set(today, forKey: lastSentKey)
        return summary
    }

    private static func resetCounters(_ defaults: UserDefaults) {
        for key in [scansKey, deletedKey, decidedKey, keepAllKey] { defaults.set(0, forKey: key) }
        defaults.removeObject(forKey: minutesKey)
    }

    private static var started = false

    /// Started at launch, not when Pixora goes to the background: the SDK sends its queue on a
    /// timer and as the app leaves, and it misses both if it starts that late.
    static func start() {
        guard sharing else { return discardQueued() }
        guard !started else { return }
        // The organization's namespace, from the dashboard's Setup page: without it signals go to
        // the shared namespace, and this organization's dashboard never shows them.
        let namespace = Bundle.main.object(forInfoDictionaryKey: "TelemetryDeckNamespace") as? String
        let config = TelemetryDeck.Config(
            appID: appID, namespace: namespace?.isEmpty == false ? namespace : nil)
        // Only Pixora's daily signal, plus the SDK's one-time install signal; no signal per session.
        config.sendNewSessionBeganSignal = false
        TelemetryDeck.initialize(config: config)
        started = true
    }

    /// Called when Pixora opens, right after a scan or a deletion, and on the way out. The SDK
    /// sends only while Pixora is open (on the way out it saves its queue for the next launch),
    /// so the day's signal and any activity are sent while the person is still here.
    static func flush(now: Date = Date(), force: Bool = false) {
        guard sharing, let summary = takeSummary(now: now, force: force) else { return }
        start()
        TelemetryDeck.signal(signal, parameters: parameters(summary))
    }

    /// The person's answer, from Home's card or Settings.
    static func setSharing(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: answeredKey)
        defaults.set(on, forKey: sharingKey)
        if on, defaults == .standard {
            // The first signal goes while Pixora is open, so the dashboard shows the person at once.
            start()
            flush(force: true)
        }
        if !on {
            // Nothing counted while sharing was off is sent later.
            resetCounters(defaults)
            if defaults == .standard { stop() }
        }
    }

    /// A No stops the SDK at once and drops the signals it holds for later, so nothing queued
    /// before the answer is sent after it, now or at the next launch.
    static func stop() {
        if started { TelemetryDeck.terminate() }
        started = false
        discardQueued()
    }

    /// Where the SDK keeps signals it could not send yet (its documented default location).
    static var queueFile: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("telemetrysignalcache")
    }

    /// Removes signals the SDK saved for a later launch. Runs at every launch without sharing.
    static func discardQueued() {
        guard let queueFile else { return }
        try? FileManager.default.removeItem(at: queueFile)
    }
}
