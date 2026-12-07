import Photos
import SwiftUI

/// The review state: scanned photos, groups, clean-up picks and the deletion journal.
/// Split by concern into `LibraryStore+Scan`, `+Review`, `+Cleanup`, `+Deletion` and `+AI`.
/// Views read this state and change it only through the store's methods.
@MainActor final class LibraryStore: ObservableObject {
    @Published var groups: [PhotoGroup] = [] { didSet { derived.reset() } }
    @Published var currentID: String?
    @Published var message: String?
    @Published var activity: String?
    /// Photos read and photos to read in the scan in progress; nil when no scan runs.
    @Published var scanProgress: ScanProgress?
    /// Lets Home finish its illustration after a successful foreground scan.
    @Published var scanCompletion: UUID?
    @Published var scanStartedAt = Date()
    @Published var scanning = false
    @Published var analyzing = false
    @Published var deleting = false
    /// Set while a regroup at a new similarity level runs; the latest regroup's ID.
    @Published var regroupID: UUID?
    @Published var limited = false
    @Published var photosAccessDenied = false
    @Published var failureCount = 0
    /// Deletions sent to Photos and not yet confirmed. Empty when nothing needs verifying.
    @Published var pending: [PendingDeletion] = []
    /// Everything Pixora has deleted so far.
    @Published var cleared = ClearedTotals() { didSet { derived.reset() } }
    /// The last Delete, shown until the person closes its summary.
    @Published var lastDeletion: DeletionSummary?
    /// Photos kept on purpose in a clean-up section, so they stop showing there.
    @Published var keptInCleanup: Set<String> = [] { didSet { derived.reset() } }
    /// How many scanned photos the groups were last built from. When it differs from the scan,
    /// a scan was interrupted before grouping, and the groups are rebuilt on launch.
    var groupedCount: Int?
    /// Groups decided or skipped on their own screens, most recent last, so Back can reopen them.
    /// Kept only while the app runs and cleared once their photos are deleted.
    @Published var history: [String] = []
    var analysisTask: Task<Void, Never>?
    var scanTask: Task<Void, Never>?
    /// Set by Pause: the scan finishes with the photos read so far instead of reading the rest.
    @Published var pausing = false
    /// Photos a paused scan has not read yet, so Home can offer to continue. 0 after a full scan.
    @Published var unscanned = 0
    var generation = UUID()
    var analysisRun = UUID()
    let directory: URL
    /// Where Pixora keeps its own files, such as calibration labels.
    var dataDirectory: URL { directory }
    let session: URLSession
    var stateURL: URL { directory.appendingPathComponent("library.json") }
    /// Written by earlier versions; imported into the database once, then removed.
    var legacyIndexURL: URL { directory.appendingPathComponent("scan-index.json") }
    /// Every scanned photo, so scans resume and skip unchanged photos.
    let database: ScanDatabase?
    /// Every photo from the last scan, so a new similarity level regroups without reading Photos.
    @Published var scanned: [Shot] = [] { didSet { derived.reset() } }
    /// Lists and totals worked out from the state above, kept until that state changes. Home and
    /// the Similar screen read them many times per redraw, and on a library of thousands of
    /// photos working them out each time made every screen change wait.
    let derived = DerivedState()
    /// What the last scan did and how long it took, shown on Home.
    @Published var lastScan: ScanSummary?
    /// The last finished scan as Home shows it, kept across launches.
    @Published var lastScanRecord: ScanRecord?
    /// Shots are written to the database in batches of this size; each batch is a checkpoint.
    static let checkpointSize = 50
    let previews: PreviewStore
    let writer: LibraryWriter
    var measuring = false
    /// Every scanned photo's size, once all of them are measured.
    var libraryBytes: Int64? {
        derived.cached(\.libraryBytes) {
            scanned.isEmpty || scanned.contains { $0.bytes == nil && $0.assetIdentifier != nil } ? nil : scanned.bytes
        }
    }
    /// Space the extras of groups waiting for review would free if the suggested photo is kept.
    var suggestedBytes: Int64 {
        derived.cached(\.suggestedBytes) {
            pendingGroups.map { $0.clearable.filter { [best = $0.bestID] in $0.id != best }.bytes }.reduce(0, +)
        }
    }
    /// Space the decided groups free once their extras are deleted.
    var queuedBytes: Int64 { queuedGroups.map(\.extras.bytes).reduce(0, +) }
    /// Groups waiting for review, the largest first (`PhotoGroup.reviewOrder`).
    var pendingGroups: [PhotoGroup] {
        derived.cached(\.pendingGroups) { PhotoGroup.reviewOrder(groups.filter(\.needsReview)) }
    }
    /// Groups the person has decided, whose extras wait to be deleted together.
    var queuedGroups: [PhotoGroup] {
        derived.cached(\.queuedGroups) { groups.filter(\.queued).sorted { $0.queuedAt! < $1.queuedAt! } }
    }
    /// Photos Apple allows in one deletion request from Pixora, so the confirmation stays readable.
    /// Not tied to the main actor: PhotoKit code checks it off the main actor too.
    nonisolated static let maxBatch = 500
    /// Review choices wait while a deletion runs or needs verifying: its journal describes the
    /// groups as they were, and nothing may rewrite them until it is resolved.
    var reviewLocked: Bool { deleting || !pending.isEmpty }
    var regrouping: Bool { regroupID != nil }
    /// Delete waits for the scan and for regrouping too, since both replace the groups it deletes from.
    var canDelete: Bool { !reviewLocked && !scanning && !regrouping }
    /// True when demo photos would replace groups from the owner's own library.
    var hasRealProgress: Bool { groups.contains { !$0.isDemo } }
    /// The bundled sample photos are on screen instead of the person's own library.
    var showingDemo: Bool { groups.first?.isDemo == true }
    var current: PhotoGroup? { groups.first { $0.id == currentID && $0.needsReview } }
    init(directory: URL? = nil, session: URLSession = .shared) {
        self.directory =
            directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pixora", isDirectory: true)
        self.session = session
        previews = PreviewStore(directory: self.directory)
        writer = LibraryWriter(url: self.directory.appendingPathComponent("library.json"))
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        // Photos exported for the December 2026 AI test. The export is gone, so remove any left behind.
        try? FileManager.default.removeItem(at: self.directory.appendingPathComponent("ai-test"))
        database = try? ScanDatabase(url: self.directory.appendingPathComponent("scan.sqlite"))
        do {
            excludeFromBackup()
            if let data = try? Data(contentsOf: stateURL) {
                let saved = try JSONDecoder().decode(SavedLibrary.self, from: data)
                groups = saved.groups
                pending = saved.journal
                cleared = saved.cleared
                keptInCleanup = saved.keptInCleanup
                groupedCount = saved.groupedCount
                unscanned = saved.unscanned ?? 0
                lastScanRecord = saved.lastScan
            }
            if let database {
                if let data = try? Data(contentsOf: legacyIndexURL),
                    let index = try? JSONDecoder().decode(ScanIndex.self, from: data)
                {
                    try database.save(index.shots)
                    try? FileManager.default.removeItem(at: legacyIndexURL)
                }
                scanned = try database.allShots()
            }
        } catch { message = "Your saved review could not be restored. Please scan Photos again." }
        if database == nil { message = "Pixora could not open its photo index. Restart the app and try again." }
        if ProcessInfo.processInfo.arguments.contains("--demo") { demo() }
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-seed") { seedForUITests() }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-scanning") { showScanForUITests() }
            // Home before the first scan, whatever earlier tests saved. Only in memory.
            if ProcessInfo.processInfo.arguments.contains("--ui-test-empty") {
                groups = []
                scanned = []
                unscanned = 0
                lastScanRecord = nil
            }
            // With the seed: more groups than one page of Similar photos, without Photos identifiers.
            if ProcessInfo.processInfo.arguments.contains("--ui-test-many-groups") {
                let signature = PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 0)
                groups = (0..<35).map { index in
                    let shots = ["a", "b"].map {
                        Shot(
                            id: "many-\(index)-\($0)", assetIdentifier: nil, label: "\(index)\($0)", created: nil,
                            modified: nil, signature: signature, demoImage: nil)
                    }
                    return PhotoGroup(
                        id: "many-\(index)", title: "Group \(index + 1)", shots: shots, bestID: shots[0].id,
                        kept: [shots[0].id])
                }
                scanned = groups.flatMap(\.shots)
                // As if grouped already, so the launch does not regroup these look-alike shots.
                groupedCount = scanned.count
                unscanned = 0
            }
        #endif
        // Checks Photos first, so photos deleted meanwhile are dropped before any regrouping.
        measureSizes()
    }

    /// The review state without feature prints. Prints live in the database, and leaving them
    /// out keeps this file small enough to rewrite on every choice.
    private var savedState: SavedLibrary {
        SavedLibrary(
            groups: groups.map { group in
                var copy = group
                copy.shots = group.shots.map(\.withoutPrint)
                return copy
            }, journal: pending, cleared: cleared, keptInCleanup: keptInCleanup, groupedCount: groupedCount,
            unscanned: unscanned, lastScan: lastScanRecord)
    }
    func persist() async throws {
        try await writer.writeNow(savedState)
    }
    func save() {
        writer.enqueue(savedState) { [weak self] in
            Task { @MainActor in
                self?.message = "Your changes could not be saved. Keep the app open and try again."
            }
        }
    }
    #if DEBUG
        /// The scan screen held in place, so UI tests and the accessibility audit can see it without
        /// reading Photos. Nothing scans.
        private func showScanForUITests() {
            scanProgress = ScanProgress(done: 1_240, total: 7_057)
            activity = "Finding similar photos · 1240 of 7057"
            scanning = true
            if ProcessInfo.processInfo.arguments.contains("--ui-test-scan-complete") {
                seedForUITests()
                unscanned = 0
                scanCompletion = UUID()
                scanning = false
                activity = nil
                scanProgress = nil
                return
            }
            // With this flag the count keeps rising at a scan's pace, to watch the counter move.
            guard ProcessInfo.processInfo.arguments.contains("--ui-test-scanning-live") else { return }
            Task { @MainActor [weak self] in
                while let self, self.scanning, var progress = self.scanProgress, progress.done < progress.total {
                    try? await Task.sleep(for: .milliseconds(40))
                    progress.done += Int.random(in: 1...4)
                    progress.done = min(progress.done, progress.total)
                    self.scanProgress = progress
                }
            }
        }

        /// In-memory groups with no PhotoKit identifiers, so UI tests can never touch a real photo.
        private func seedForUITests() {
            let signature = PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 0)
            func shot(_ id: String) -> Shot {
                Shot(
                    id: id, assetIdentifier: nil, label: id, created: nil, modified: nil, signature: signature,
                    demoImage: nil)
            }
            failureCount = 2
            // Each seeded launch starts clean: earlier tests may have kept or queued seeded items.
            keptInCleanup = []
            groups = [
                PhotoGroup(
                    id: "seed-0", title: "Seeded group", shots: [shot("s1"), shot("s2")], bestID: "s1", kept: ["s1"]),
                PhotoGroup(id: "seed-lone", title: "One of a kind", shots: [shot("s3")], bestID: "s3", kept: ["s3"]),
            ]
            // One of each clean-up section. None has a Photos identifier, so nothing real is touched.
            var screenshots = [shot("shot-1"), shot("shot-2")]
            for index in screenshots.indices {
                screenshots[index].screenshot = true
                screenshots[index].bytes = 2_000_000
            }
            var video = shot("video-1")
            video.duration = 95
            video.bytes = 240_000_000
            var blurry = shot("blurry-1")
            blurry.screenshot = false
            blurry.features = ShotFeatures(
                quality: QualitySignals(sharpness: 1, exposure: 0.8, aesthetics: -0.9))
            scanned = [shot("s1"), shot("s2"), shot("s3")] + screenshots + [video, blurry]
            groupedCount = scanned.count
            unscanned = 2_140
            // As if an earlier Delete freed space, so Home shows its running total.
            cleared = ClearedTotals(photos: 12, bytes: 48_000_000)
            lastScanRecord = ScanRecord(date: Date().addingTimeInterval(-7_200), items: 7, new: 7, skipped: 0)
        }
    #endif
    func demo() {
        guard !deleting, !scanning else { return }
        // The journal is the only record of an unverified deletion, so it must not be replaced.
        guard pending.isEmpty else {
            message = "A previous deletion needs verification. Scan Photos again before using demo photos."
            return
        }
        pause()
        generation = UUID()
        currentID = nil
        failureCount = 0
        // The demo replaces the real groups, so a paused scan is started afresh afterwards.
        unscanned = 0
        let samples = [
            ("Studio cat", (1...4).map { "studio-cat-\($0)" }),
            ("Evening walk", Array(repeating: "forest", count: 3)),
            ("Mountain weekend", Array(repeating: "mountain", count: 3)),
        ]
        groups = samples.enumerated().compactMap { index, sample in
            let (title, names) = sample
            guard let path = Bundle.main.path(forResource: names[1], ofType: "jpg"),
                let cover = UIImage(contentsOfFile: path),
                let signature = try? PhotoSignature.make(cover)
            else { return nil }
            let shots = names.enumerated().map { offset, name in
                Shot(
                    id: "demo-\(index)-\(offset + 1)", assetIdentifier: nil, label: "Photo \(offset + 1)",
                    created: nil, modified: nil, signature: signature, demoImage: name)
            }
            return PhotoGroup(
                id: "demo-\(index)", title: title, shots: shots, bestID: shots[1].id, kept: [shots[1].id])
        }
        message = nil
        save()
    }
    func toggle(_ shot: Shot, in groupID: String) {
        guard !reviewLocked, let index = groups.firstIndex(where: { $0.id == groupID && !$0.reviewed }) else { return }
        if groups[index].kept.contains(shot.id) {
            guard !groups[index].protectedIDs.contains(shot.id) else { return }
            groups[index].kept.remove(shot.id)
        } else {
            groups[index].kept.insert(shot.id)
        }
        groups[index].manuallyEdited = true
        save()
    }
    func pause() {
        analysisRun = UUID()
        analysisTask?.cancel()
        analysisTask = nil
        analyzing = false
        if !scanning { activity = nil }
    }
    /// The folder holds re-creatable previews, and review state that only makes sense with them.
    /// The flag can be lost when a folder is restored or moved, so it is set on every launch.
    private func excludeFromBackup() {
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}

extension LibraryStore {
    /// What a scan after adding photos found, so adding photos never looks like nothing happened.
    static func addedMessage(added: Int, newGroups: Int) -> String {
        let photos = added == 1 ? "1 photo" : "\(added) photos"
        if newGroups > 0 {
            return "Added \(photos). \(newGroups) new \(newGroups == 1 ? "group" : "groups") to review."
        }
        return
            "Added \(photos). None of them has a similar photo among the ones Pixora can see, so there is nothing new to review."
    }
}

/// Values worked out from the store's state, kept until `reset()`. Not published: they change
/// only when the state they come from does, and that state is published.
@MainActor final class DerivedState {
    var pendingGroups: [PhotoGroup]?
    var queuedGroups: [PhotoGroup]?
    var doneGroups: [PhotoGroup]?
    var suggestedBytes: Int64?
    var libraryBytes: Int64??
    var summary: LibrarySummary?
    var candidates: [CleanupKind: [Shot]] = [:]

    func reset() {
        pendingGroups = nil
        queuedGroups = nil
        doneGroups = nil
        suggestedBytes = nil
        libraryBytes = nil
        summary = nil
        candidates = [:]
    }

    func cached<Value>(_ key: ReferenceWritableKeyPath<DerivedState, Value?>, _ make: () -> Value) -> Value {
        if let value = self[keyPath: key] { return value }
        let value = make()
        self[keyPath: key] = value
        return value
    }
}
