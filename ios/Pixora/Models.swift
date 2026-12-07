import CryptoKit
import Foundation
import UIKit

struct PhotoSignature: Codable, Sendable {
    let hash: UInt64
    let colors: [Double]
    let aspect: Double
    let sharpness: Double
    static func make(_ image: UIImage) throws -> Self {
        guard let cg = image.cgImage else { throw AppFailure.message("This photo could not be read.") }
        var pixels = [UInt8](repeating: 0, count: 128 * 128 * 4)
        let made = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 128, height: 128))
            return true
        }
        guard made else { throw AppFailure.message("This photo could not be compared.") }
        func light(_ x: Int, _ y: Int) -> Double {
            let i = (y * 128 + x) * 4
            return Double(pixels[i]) * 0.299 + Double(pixels[i + 1]) * 0.587 + Double(pixels[i + 2]) * 0.114
        }
        var hash: UInt64 = 0
        var sharpness = 0.0
        for y in 0..<8 {
            for x in 0..<8 {
                if light(x * 14 + 7, y * 16 + 8) > light((x + 1) * 14 + 7, y * 16 + 8) {
                    hash |= UInt64(1) << (y * 8 + x)
                }
            }
        }
        var colors: [Double] = []
        for y in 0..<8 {
            for x in 0..<8 {
                let i = ((y * 16 + 8) * 128 + x * 16 + 8) * 4
                colors.append(contentsOf: pixels[i..<i + 3].map(Double.init))
            }
        }
        for y in 1..<127 {
            for x in 1..<127 {
                sharpness += abs(
                    4 * light(x, y) - light(x - 1, y) - light(x + 1, y) - light(x, y - 1) - light(x, y + 1))
            }
        }
        return Self(hash: hash, colors: colors, aspect: Double(cg.width) / Double(cg.height), sharpness: sharpness)
    }
}
struct Shot: Codable, Identifiable, Sendable {
    let id: String
    let assetIdentifier: String?
    let label: String
    let created: Date?
    let modified: Date?
    let signature: PhotoSignature
    let demoImage: String?
    /// Vision feature print, burst, place and quality signals. Nil for demo photos and old scans.
    var features: ShotFeatures? = nil
    /// Size of the photo's files in Photos. Nil until measured, and for demo photos.
    var bytes: Int64? = nil
    /// Marked with a heart in Photos. Nil until read.
    var favorite: Bool? = nil
    /// Edited in Photos. Nil until read.
    var edited: Bool? = nil
    /// Favorites and edited photos are always kept: someone chose them, or put work into them.
    var protected: Bool { favorite == true || edited == true }
    /// Why the photo is always kept, for its label.
    var protection: String? { favorite == true ? "Favorite" : edited == true ? "Edited" : nil }
    var protectionIcon: String { favorite == true ? "heart.fill" : "pencil" }
    /// Taken with the side and volume buttons. Nil until read.
    var screenshot: Bool? = nil
    /// Length of a video in seconds. Nil for photos.
    var duration: TimeInterval? = nil
    var isVideo: Bool { duration != nil }
    /// Screenshots and videos have their own sections, so only other photos are grouped.
    var groupable: Bool { !isVideo && screenshot != true }
}
struct AIReview: Codable, Sendable {
    let bestShotId: String
    let reason: String
    let confidence: String
    let model: String
    let analyzedAt: String
}
struct PhotoGroup: Codable, Identifiable, Sendable {
    let id: String
    var title: String
    var shots: [Shot]
    var bestID: String
    var kept: Set<String>
    var reviewed = false
    var manuallyEdited = false
    var ai: AIReview?
    /// Why the on-device pick won, and how sure it is. Nil for groups saved before this existed.
    var localConfidence: BestShot.Confidence? = nil
    var localReasons: [String]? = nil
    /// When the person decided which photos to keep. The extras then wait with other decided
    /// groups so they can be deleted together, with one Photos confirmation.
    var queuedAt: Date? = nil
    /// Set for photos picked in a clean-up section, such as screenshots. Such a group exists
    /// only while it waits to be deleted: putting it back returns the photos to their section.
    var cleanup: CleanupKind? = nil
    var isDemo: Bool { shots.first?.demoImage != nil }
    var queued: Bool { queuedAt != nil && !reviewed }
    /// The photos that are not kept.
    var extras: [Shot] { shots.filter { !kept.contains($0.id) } }
    /// Photos that are always kept.
    var protectedIDs: Set<String> { Set(shots.filter(\.protected).map(\.id)) }
    /// Photos that can be cleared.
    var clearable: [Shot] { shots.filter { !$0.protected } }
    /// The order people see a group in: the suggested photo first, then the others as taken.
    var suggestedFirst: [Shot] {
        guard let best = shots.firstIndex(where: { $0.id == bestID }), best > 0 else { return shots }
        var ordered = shots
        ordered.insert(ordered.remove(at: best), at: 0)
        return ordered
    }
    /// A lone photo has nothing to compare, and a group of protected photos has nothing to
    /// clear, so neither joins the review queue.
    var needsReview: Bool {
        cleanup == nil && !reviewed && queuedAt == nil && shots.count > 1 && !clearable.isEmpty
    }
}

extension PhotoGroup {
    /// The order groups are reviewed in: the ones with the most photos to clear first, so a few
    /// decisions free the most. Ties go to the larger size, then keep the scan's order (newest
    /// first), so the list does not shuffle between launches.
    /// How far the review of similar groups has come. Only groups that were ever worth a decision
    /// count: lone photos, groups of protected photos and clean-up picks stay out, so the bar
    /// does not start half full.
    static func reviewProgress(_ groups: [PhotoGroup]) -> (decided: Int, total: Int) {
        let similar = groups.filter {
            $0.cleanup == nil && $0.shots.count > 1 && ($0.reviewed || $0.queuedAt != nil || !$0.clearable.isEmpty)
        }
        return (similar.filter { !$0.needsReview }.count, similar.count)
    }

    static func reviewOrder(_ groups: [PhotoGroup]) -> [PhotoGroup] {
        // The keys are worked out once per group, not in every comparison.
        groups.enumerated()
            .map {
                (
                    offset: $0.offset, group: $0.element, count: $0.element.clearable.count,
                    bytes: $0.element.clearable.bytes
                )
            }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                if a.bytes != b.bytes { return a.bytes > b.bytes }
                return a.offset < b.offset
            }
            .map(\.group)
    }
}
enum PhotoGrouping {
    /// Clusters and merges a finished scan away from the main actor.
    static func build(from shots: [Shot], previous: [PhotoGroup], level: SimilarityLevel = .standard) async
        -> [PhotoGroup]
    {
        let similar = merge(clusters: clusters(from: shots, level: level), previous: previous)
        return similar + carryCleanup(previous, shots: shots, similar: similar)
    }
    static func clusters(from shots: [Shot], level: SimilarityLevel = .standard) -> [[Shot]] {
        SimilarityEngine.clusters(from: shots.filter(\.groupable), level: level)
    }
    /// Clean-up picks still waiting to be deleted survive a new scan, without photos that are
    /// gone, changed, now protected or now in a similar group.
    static func carryCleanup(_ previous: [PhotoGroup], shots: [Shot], similar: [PhotoGroup]) -> [PhotoGroup] {
        let current = Dictionary(shots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let grouped = Set(similar.flatMap(\.shots).map(\.id))
        return previous.compactMap { group in
            guard group.cleanup != nil, group.queued else { return nil }
            var copy = group
            copy.shots = group.shots.compactMap { shot in
                guard let now = current[shot.id], now.modified == shot.modified, !now.protected,
                    !grouped.contains(shot.id)
                else { return nil }
                return now
            }
            guard let first = copy.shots.first else { return nil }
            copy.bestID = first.id
            copy.kept = []
            return copy
        }
    }
    /// Turns scan clusters into review groups. Photos with no similar match are left out.
    static func merge(clusters: [[Shot]], previous: [PhotoGroup]) -> [PhotoGroup] {
        let known = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A finished group keeps its original ID after its extras are deleted, so
        // its surviving photos must be recognised one by one on the next scan.
        var reviewed: [String: PhotoGroup] = [:]
        for group in previous where group.reviewed {
            for shot in group.shots { reviewed[shot.id] = group }
        }
        return clusters.filter { $0.count > 1 }.enumerated().map { index, shots in
            let id = stableID(shots.map(\.id).sorted().joined(separator: ":"))
            if let cached = known[id], zip(cached.shots, shots).allSatisfy({ $0.modified == $1.modified }),
                cached.shots.count == shots.count
            {
                return cached
            }
            let pick = BestShot.choose(shots)
            let unchangedAndReviewed = shots.allSatisfy { shot in
                reviewed[shot.id]?.shots.first(where: { $0.id == shot.id })?.modified == shot.modified
            }
            if unchangedAndReviewed, let prior = shots.first.flatMap({ reviewed[$0.id] }) {
                let ids = Set(shots.map(\.id))
                let keepsBest = ids.contains(prior.bestID)
                return PhotoGroup(
                    id: id, title: prior.title, shots: shots, bestID: keepsBest ? prior.bestID : pick.id, kept: ids,
                    reviewed: true, manuallyEdited: prior.manuallyEdited, ai: keepsBest ? prior.ai : nil)
            }
            return PhotoGroup(
                id: id, title: "\(PhotoGroup.numberedTitle)\(index + 1)", shots: shots, bestID: pick.id,
                kept: Set(shots.filter(\.protected).map(\.id)).union([pick.id]),
                localConfidence: pick.confidence, localReasons: pick.reasons)
        }
    }
}
/// Sections beside the similar groups, each cleared its own way.
enum CleanupKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case screenshots, videos, lowQuality
    var id: Self { self }
    var title: String {
        switch self {
        case .screenshots: "Screenshots"
        case .videos: "Large videos"
        case .lowQuality: "Blurry and dark photos"
        }
    }
    var icon: String {
        switch self {
        case .screenshots: "iphone"
        case .videos: "video"
        case .lowQuality: "camera.aperture"
        }
    }
    /// Shown at the top of the section.
    var explanation: String {
        switch self {
        case .screenshots:
            "Oldest first. Clear the ones you no longer need, and keep the rest so they stop showing here."
        case .videos: "Largest first. Videos often take more space than all your photos together."
        case .lowQuality:
            "Very blurry or dark photos that have no similar photo to replace them. All are selected: check them, and tap any you want to keep."
        }
    }
    /// Low-quality photos are mostly accidental, so they start selected; the others start empty.
}

/// Finds photos so blurry or dark that hardly anyone would keep them. Two signals must agree:
/// Apple's aesthetics score is clearly negative, and the photo is blurred or almost black.
/// Calibrated on blurred and darkened test photos; normal photos score above 0.
enum LowQuality {
    static let aesthetics = -0.3
    static let sharpness = 3.5
    static let exposure = 0.1

    static func isPoor(_ shot: Shot) -> Bool {
        guard shot.groupable, let quality = shot.features?.quality, !quality.isUtility,
            let score = quality.aesthetics
        else { return false }
        return score <= aesthetics && (quality.sharpness < sharpness || quality.exposure < exposure)
    }

    /// Why a photo is in the section, under its thumbnail, so nothing is cleared on trust alone.
    static func reason(_ shot: Shot) -> String? {
        guard isPoor(shot), let quality = shot.features?.quality else { return nil }
        switch (quality.sharpness < sharpness, quality.exposure < exposure) {
        case (true, true): return "Blurry and dark"
        case (true, false): return "Very blurry"
        default: return "Very dark"
        }
    }
}
struct PendingDeletion: Codable, Sendable {
    let groupID: String
    let kept: Set<String>
    let removed: [String]
}
/// Photos Pixora has deleted from the library, added up over every deletion.
struct ClearedTotals: Codable, Sendable, Equatable {
    var photos = 0
    var bytes: Int64 = 0
}
/// What one Delete did, shown right after it.
struct DeletionSummary: Identifiable, Sendable, Equatable {
    let id = UUID()
    let photos: Int
    let groups: Int
    let bytes: Int64
    let demo: Bool
}
/// The last finished scan, saved so a returning person sees what it found without scanning again.
struct ScanRecord: Codable, Sendable, Equatable {
    let date: Date
    /// Photos and videos the scan covered.
    let items: Int
    /// Items read for the first time, or again because they changed.
    let new: Int
    /// Items Photos could not give, such as originals that failed to download from iCloud.
    let skipped: Int

    /// One line under the Library title, such as "Checked 2 hours ago · 12 new".
    func statusText(now: Date = Date()) -> String {
        let when =
            now.timeIntervalSince(date) < 60
            ? "just now" : date.formatted(.relative(presentation: .named, unitsStyle: .wide))
        var text = "Checked \(when) · " + (new == 0 ? "nothing new" : "\(new.formatted()) new")
        if skipped > 0 { text += " · \(skipped.formatted()) could not be read" }
        return text
    }
}

struct SavedLibrary: Codable, Sendable {
    var groups: [PhotoGroup]
    /// Deletions sent to Photos and not yet confirmed, one per group.
    var journal: [PendingDeletion]
    var cleared = ClearedTotals()
    /// Photos kept on purpose in a clean-up section, so they stop showing there.
    var keptInCleanup: Set<String> = []
    /// How many scanned photos the groups were last built from. Nil before this was saved.
    var groupedCount: Int? = nil
    /// Photos a paused scan has not read yet. Nil before this was saved.
    var unscanned: Int? = nil
    /// The last finished scan. Nil before this was saved.
    var lastScan: ScanRecord? = nil

    init(
        groups: [PhotoGroup], pending: PendingDeletion? = nil, journal: [PendingDeletion] = [],
        cleared: ClearedTotals = ClearedTotals(), keptInCleanup: Set<String> = [], groupedCount: Int? = nil,
        unscanned: Int? = nil, lastScan: ScanRecord? = nil
    ) {
        self.lastScan = lastScan
        self.groupedCount = groupedCount
        self.unscanned = unscanned
        self.groups = groups
        self.journal = journal + (pending.map { [$0] } ?? [])
        self.cleared = cleared
        self.keptInCleanup = keptInCleanup
    }

    private enum CodingKeys: String, CodingKey {
        case groups, journal, pending, cleared, keptInCleanup, groupedCount, unscanned, lastScan
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groups = try container.decode([PhotoGroup].self, forKey: .groups)
        // Versions before batch deletion saved at most one entry, as `pending`.
        journal =
            try container.decodeIfPresent([PendingDeletion].self, forKey: .journal)
            ?? (try container.decodeIfPresent(PendingDeletion.self, forKey: .pending)).map { [$0] } ?? []
        cleared = try container.decodeIfPresent(ClearedTotals.self, forKey: .cleared) ?? ClearedTotals()
        keptInCleanup = try container.decodeIfPresent(Set<String>.self, forKey: .keptInCleanup) ?? []
        groupedCount = try container.decodeIfPresent(Int.self, forKey: .groupedCount)
        unscanned = try container.decodeIfPresent(Int.self, forKey: .unscanned)
        lastScan = try container.decodeIfPresent(ScanRecord.self, forKey: .lastScan)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(groups, forKey: .groups)
        try container.encode(journal, forKey: .journal)
        try container.encode(cleared, forKey: .cleared)
        try container.encode(keptInCleanup, forKey: .keptInCleanup)
        try container.encodeIfPresent(groupedCount, forKey: .groupedCount)
        try container.encodeIfPresent(unscanned, forKey: .unscanned)
        try container.encodeIfPresent(lastScan, forKey: .lastScan)
    }
}
/// Every photo from the last scan, including ones with no match, so a new similarity
/// level can regroup without reading Photos again. Saved apart from the review state,
/// because it is large and changes only when a scan finishes.
struct ScanIndex: Codable, Sendable {
    var shots: [Shot]
}
enum AppFailure: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let message) = self { return message }
        return nil
    }
}
func stableID(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
}

/// Switches for features that are built but not part of the current release.
enum Features {
    /// AI best-shot comparison. Off for the phase 1 beta: picks come from this iPhone only, and
    /// no photo leaves it. The code stays for v1.1.
    static let ai = false
}

extension PhotoGroup {
    /// The name people see: when the moment was taken, the way Photos shows dates ("Today, 14:32",
    /// "Sat, 30 Nov", "12 Mar 2024"). A number said nothing about which moment it was. Demo and
    /// clean-up names, and groups whose photos have no date, keep their stored title.
    var name: String {
        guard title.hasPrefix(Self.numberedTitle), let first = shots.compactMap(\.created).min() else {
            return title
        }
        return Self.dateName(first)
    }

    /// Titles are still stored as "Similar photos N", so older saves read the same way.
    static let numberedTitle = "Similar photos "

    /// English month and day names, as in the rest of the app, with the region's clock and order.
    static func dateName(
        _ date: Date, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = Locale(languageCode: .english, languageRegion: Locale.current.region)
    ) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = date.formatted(style.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return "Today, \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "Yesterday, \(time)"
        }
        style = style.day().month(.abbreviated)
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(style.weekday(.abbreviated))
        }
        return date.formatted(style.year())
    }
}

/// The word for a set of photos and videos, so a label never calls a video a photo: "photos",
/// "videos", or "items" when there are both.
enum MediaNoun {
    static func noun(_ shots: [Shot]) -> String {
        let videos = shots.filter(\.isVideo).count
        let one = shots.count == 1
        if videos == 0 { return one ? "photo" : "photos" }
        if videos == shots.count { return one ? "video" : "videos" }
        return "items"
    }

    /// "3 photos", "1 video", "5 items".
    static func count(_ shots: [Shot]) -> String {
        "\(shots.count.formatted()) \(noun(shots))"
    }
}
