import Foundation
import TelemetryDeck

/// A few numbers about how the beta is used, kept on this iPhone and, only with the person's
/// consent, sent to TelemetryDeck: that Pixora was used that day, how many scans the person
/// finished and how many photos were deleted. Never photos, file names, Photos identifiers or
/// places. They answer the beta's exit criteria: how many people come back, scan and delete.
@MainActor enum UsageStats {
    static let sharingKey = "usageSharing"
    static let answeredKey = "usageSharingAnswered"
    static let scansKey = "usageScans"
    static let deletedKey = "usageDeleted"
    static let lastSentKey = "usageLastSentDay"
    /// The one signal Pixora sends. TelemetryDeck counts unique users per day from it.
    static let signal = "Pixora.daily"

    struct Summary: Equatable {
        let scans: Int
        let photosDeleted: Int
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
        guard scans > 0 || deleted > 0 || lastSentDay != today else { return nil }
        return Summary(scans: scans, photosDeleted: deleted)
    }

    nonisolated static func parameters(_ summary: Summary) -> [String: String] {
        ["scans": String(summary.scans), "photosDeleted": String(summary.photosDeleted)]
    }

    nonisolated static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A scan the person started finished, paused ones included. Background checks do not count.
    static func scanFinished(defaults: UserDefaults = .standard) {
        guard counting(defaults) else { return }
        defaults.set(defaults.integer(forKey: scansKey) + 1, forKey: scansKey)
        if defaults == .standard { flush() }
    }

    /// Real photos deleted through Photos. Demo deletions do not count.
    static func deleted(_ photos: Int, defaults: UserDefaults = .standard) {
        guard photos > 0, counting(defaults) else { return }
        defaults.set(defaults.integer(forKey: deletedKey) + photos, forKey: deletedKey)
        if defaults == .standard { flush() }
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
        guard
            let summary = due(
                scans: defaults.integer(forKey: scansKey), deleted: defaults.integer(forKey: deletedKey),
                lastSentDay: force ? nil : defaults.string(forKey: lastSentKey), today: today)
        else { return nil }
        defaults.set(0, forKey: scansKey)
        defaults.set(0, forKey: deletedKey)
        defaults.set(today, forKey: lastSentKey)
        return summary
    }

    private static var started = false

    /// Started at launch, not when Pixora goes to the background: the SDK sends its queue on a
    /// timer and as the app leaves, and it misses both if it starts that late.
    static func start() {
        guard sharing, !started else { return }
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
            defaults.set(0, forKey: scansKey)
            defaults.set(0, forKey: deletedKey)
        }
    }
}
