import SwiftUI
import Photos

@MainActor final class LibraryStore: ObservableObject {
    @Published var groups: [PhotoGroup] = []
    @Published var currentID: String?
    @Published var message: String?
    @Published var activity: String?
    @Published var scanning = false
    @Published var analyzing = false
    @Published var deleting = false
    @Published var limited = false
    @Published var failureCount = 0
    /// Deletions sent to Photos and not yet confirmed. Empty when nothing needs verifying.
    @Published private(set) var pending: [PendingDeletion] = []
    /// Everything Pixora has deleted so far.
    @Published private(set) var cleared = ClearedTotals()
    /// The last Delete, shown until the person closes its summary.
    @Published var lastDeletion: DeletionSummary?
    /// Photos kept on purpose in a clean-up section, so they stop showing there.
    @Published private(set) var keptInCleanup: Set<String> = []
    /// How many scanned photos the groups were last built from. When it differs from the scan,
    /// a scan was interrupted before grouping, and the groups are rebuilt on launch.
    private var groupedCount: Int?
    /// Groups decided or skipped on their own screens, most recent last, so Back can reopen them.
    /// Kept only while the app runs and cleared once their photos are deleted.
    @Published private(set) var history: [String] = []
    private var analysisTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    /// Set by Pause: the scan finishes with the photos read so far instead of reading the rest.
    @Published private(set) var pausing = false
    /// Photos a paused scan has not read yet, so Home can offer to continue. 0 after a full scan.
    @Published private(set) var unscanned = 0
    private var generation = UUID()
    private var analysisRun = UUID()
    private let directory: URL
    /// Where Pixora keeps its own files, such as calibration labels.
    var dataDirectory: URL { directory }
    private let session: URLSession
    private var stateURL: URL { directory.appendingPathComponent("library.json") }
    /// Written by earlier versions; imported into the database once, then removed.
    private var legacyIndexURL: URL { directory.appendingPathComponent("scan-index.json") }
    /// Every scanned photo, so scans resume and skip unchanged photos.
    private let database: ScanDatabase?
    /// Every photo from the last scan, so a new similarity level regroups without reading Photos.
    @Published private(set) var scanned: [Shot] = []
    /// What the last scan did and how long it took, shown on Home.
    @Published private(set) var lastScan: ScanSummary?
    /// Shots are written to the database in batches of this size; each batch is a checkpoint.
    static let checkpointSize = 50
    let previews: PreviewStore
    private let writer: LibraryWriter
    private var measuring = false
    /// Every scanned photo's size, once all of them are measured.
    var libraryBytes: Int64? {
        scanned.isEmpty || scanned.contains { $0.bytes == nil && $0.assetIdentifier != nil } ? nil : scanned.bytes
    }
    /// Space the extras of groups waiting for review would free if the suggested photo is kept.
    var suggestedBytes: Int64 { pendingGroups.map { $0.clearable.filter { [best = $0.bestID] in $0.id != best }.bytes }.reduce(0, +) }
    /// Space the decided groups free once their extras are deleted.
    var queuedBytes: Int64 { queuedGroups.map(\.extras.bytes).reduce(0, +) }
    var pendingGroups: [PhotoGroup] { groups.filter(\.needsReview) }
    /// Groups the person has decided, whose extras wait to be deleted together.
    var queuedGroups: [PhotoGroup] { groups.filter(\.queued).sorted { $0.queuedAt! < $1.queuedAt! } }
    /// Photos Apple allows in one deletion request from Pixora, so the confirmation stays readable.
    static let maxBatch = 500
    /// True when demo photos would replace groups from the owner's own library.
    var hasRealProgress: Bool { groups.contains { !$0.isDemo } }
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
        #endif
        // Checks Photos first, so photos deleted meanwhile are dropped before any regrouping.
        measureSizes()
    }

    /// Reads which photos are favorites, and the size and edit state of photos not read yet,
    /// away from the main actor. Favorites are read every time, since they change without a new
    /// scan. Protected photos are then kept in every group not finished yet.
    func measureSizes() {
        guard !measuring, !scanning else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let shots = scanned + groups.flatMap(\.shots)
        let all = Array(Set(shots.compactMap(\.assetIdentifier)))
        guard status != .notDetermined, !all.isEmpty else { return regroupIfBehind() }
        let files = Set(shots.filter { $0.assetIdentifier != nil && ($0.bytes == nil || $0.edited == nil) }.map(\.id))
        measuring = true
        let scanID = generation
        Task {
            defer { measuring = false }
            let details = await Task.detached(priority: .utility) { PhotoSizes.read(all, files: files) }.value
            let accessible = await Task.detached(priority: .utility) { PhotoSizes.accessibleCount() }.value
            guard generation == scanID, !scanning else { return }
            // Photos only answers for photos it can show, so a photo missing from the answer was
            // deleted, or is no longer in the photos Pixora may see. Never inferred without access.
            if status == .authorized || status == .limited {
                removeMissing(Set(shots.filter { $0.assetIdentifier != nil }.map(\.id)).subtracting(details.keys))
            }
            if status == .authorized || status == .limited {
                // Photos not read yet: a scan paused or closed early, or photos taken since.
                unscanned = max(0, accessible - scanned.count)
            }
            if !details.isEmpty {
                let changed = apply(details)
                let rows = scanned.filter { changed.contains($0.id) }
                if !rows.isEmpty, let database {
                    await Task.detached(priority: .utility) { try? database.save(rows) }.value
                }
            }
            regroupIfBehind()
        }
    }

    /// Drops photos that are gone from Photos, for example deleted in the Photos app or by an
    /// earlier version of Pixora, from the scan, every group and every section. A group left
    /// with nothing to decide is finished or removed. Waits while a deletion needs verifying,
    /// because its journal describes the groups as they were.
    func removeMissing(_ ids: Set<String>) {
        guard !ids.isEmpty, pending.isEmpty, !deleting, !scanning else { return }
        forget(ids)
        for id in ids { previews.remove(id: id) }
        for index in groups.indices.reversed() where groups[index].shots.contains(where: { ids.contains($0.id) }) {
            groups[index].shots.removeAll { ids.contains($0.id) }
            let remaining = Set(groups[index].shots.map(\.id))
            guard let first = groups[index].shots.first else {
                groups.remove(at: index)
                continue
            }
            groups[index].kept.formIntersection(remaining)
            if !remaining.contains(groups[index].bestID) {
                groups[index].bestID = first.id
                groups[index].ai = nil
            }
            if groups[index].needsReview && groups[index].kept.isEmpty {
                // The suggestion was deleted: suggest another rather than clearing the whole group.
                groups[index].kept = groups[index].protectedIDs.union([groups[index].bestID])
            }
            if groups[index].cleanup == nil && groups[index].queued && groups[index].extras.isEmpty {
                groups[index].queuedAt = nil
                groups[index].reviewed = true
            }
        }
        dropIdleCleanup()
        save()
    }

    /// A scan stopped before grouping, for example when the app was closed, leaves the groups
    /// behind the scan. Rebuilds them from what was read, at the person's level.
    func regroupIfBehind() {
        guard !scanned.isEmpty, groupedCount != scanned.count else { return }
        let level = UserDefaults.standard.string(forKey: "similarityLevel").flatMap(SimilarityLevel.init) ?? .standard
        regroup(level: level)
    }

    /// Stores what Photos said about each photo on the scanned photos and on every group, then
    /// keeps protected photos. Returns the IDs of photos whose details changed.
    @discardableResult func apply(_ details: [String: PhotoSizes.Details]) -> Set<String> {
        var changed = Set<String>()
        func updated(_ shot: Shot) -> Shot {
            guard let detail = details[shot.id] else { return shot }
            var copy = shot
            copy.favorite = detail.favorite
            if let bytes = detail.bytes { copy.bytes = bytes }
            if let edited = detail.edited { copy.edited = edited }
            if !shot.isVideo, let screenshot = detail.screenshot { copy.screenshot = screenshot }
            if copy.favorite != shot.favorite || copy.bytes != shot.bytes || copy.edited != shot.edited
                || copy.screenshot != shot.screenshot
            {
                changed.insert(shot.id)
            }
            return copy
        }
        scanned = scanned.map(updated)
        for index in groups.indices { groups[index].shots = groups[index].shots.map(updated) }
        applyProtection()
        if !changed.isEmpty { save() }
        return changed
    }

    /// Favorites and edited photos are always kept. Adds them to every group not finished yet;
    /// a decided group left with nothing to clear is finished.
    func applyProtection() {
        var touched = false
        // A clean-up pick never holds a protected photo: it goes back to its section, unselected.
        for index in groups.indices where groups[index].cleanup != nil && groups[index].shots.contains(where: \.protected) {
            groups[index].shots.removeAll(where: \.protected)
            if let first = groups[index].shots.first { groups[index].bestID = first.id }
            touched = true
        }
        if touched { dropIdleCleanup() }
        for index in groups.indices where !groups[index].reviewed && groups[index].cleanup == nil {
            let protected = groups[index].protectedIDs
            guard !protected.isSubset(of: groups[index].kept) else { continue }
            groups[index].kept.formUnion(protected)
            if groups[index].queuedAt != nil && groups[index].extras.isEmpty {
                groups[index].queuedAt = nil
                groups[index].reviewed = true
            }
            touched = true
        }
        if touched { save() }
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
            unscanned: unscanned)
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
        /// In-memory groups with no PhotoKit identifiers, so UI tests can never touch a real photo.
        private func seedForUITests() {
            let signature = PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 0)
            func shot(_ id: String) -> Shot {
                Shot(
                    id: id, assetIdentifier: nil, label: id, created: nil, modified: nil, signature: signature,
                    demoImage: nil)
            }
            failureCount = 2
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
        groups = [("By the lake", "lake"), ("Evening walk", "forest"), ("Mountain weekend", "mountain")].enumerated()
            .map { index, pair in
                let signature = try! PhotoSignature.make(
                    UIImage(contentsOfFile: Bundle.main.path(forResource: pair.1, ofType: "jpg")!)!)
                let shots = (1...3).map { number in
                    Shot(
                        id: "demo-\(index)-\(number)", assetIdentifier: nil, label: "Photo \(number)", created: nil,
                        modified: nil, signature: signature, demoImage: pair.1)
                }
                return PhotoGroup(
                    id: "demo-\(index)", title: pair.0, shots: shots, bestID: shots[1].id, kept: [shots[1].id])
            }
        message = nil
        save()
    }
    func toggle(_ shot: Shot, in groupID: String) {
        guard !deleting, let index = groups.firstIndex(where: { $0.id == groupID && !$0.reviewed }) else { return }
        if groups[index].kept.contains(shot.id) {
            guard !groups[index].protectedIDs.contains(shot.id) else { return }
            groups[index].kept.remove(shot.id)
        } else {
            groups[index].kept.insert(shot.id)
        }
        groups[index].manuallyEdited = true
        save()
    }
    /// Regroups the last scan at a new similarity level. Finished groups whose photos are
    /// unchanged stay finished, and nothing is read from Photos.
    func regroup(level: SimilarityLevel) {
        guard !deleting, !scanning, pending.isEmpty, !scanned.isEmpty, groups.first?.isDemo != true else { return }
        pause()
        let shots = scanned
        let previous = groups
        let scanID = generation
        activity = "Finding similar photos"
        Task {
            let merged = await Task.detached(priority: .userInitiated) {
                await PhotoGrouping.build(from: shots, previous: previous, level: level)
            }.value
            if activity == "Finding similar photos" { activity = nil }
            guard generation == scanID, !scanning, !deleting else { return }
            // Clean-up picks made while grouping ran are kept.
            let similar = merged.filter { $0.cleanup == nil }
            groups = similar + PhotoGrouping.carryCleanup(groups, shots: shots, similar: similar)
            groupedCount = shots.count
            currentID = nil
            save()
        }
    }
    /// `added` is how many photos the person just added to Pixora's limited access, so the scan
    /// can say what came of them.
    func scan(automatic: Bool, backend: String, level: SimilarityLevel = .standard, added: Int? = nil) {
        guard !deleting, !scanning else { return }
        let waitingBefore = pendingGroups.count
        pause()
        scanning = true
        message = nil
        failureCount = 0
        let scanID = UUID()
        generation = scanID
        pausing = false
        scanTask = Task {
            defer {
                scanning = false
                pausing = false
                activity = nil
            }
            do {
                let status = try await PhotoLibrary.authorize()
                limited = status == .limited
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                // Every frame of a burst is a candidate; by default Photos returns only the pick.
                options.includeAllBurstAssets = true
                let assets = PHAsset.fetchAssets(with: .image, options: options)
                let videos = PHAsset.fetchAssets(with: .video, options: options)
                guard assets.count + videos.count > 0 else {
                    throw AppFailure.message(
                        "No accessible photos yet. Choose photos in iPhone Settings, or try the demo.")
                }
                guard let database else {
                    throw AppFailure.message("Pixora could not open its photo index. Restart the app and try again.")
                }
                let started = Date()
                let known = try database.editDates()
                var seen = Set<String>()
                var todo: [Int] = []
                var screenshots = Set<String>()
                for index in 0..<assets.count {
                    let asset = assets.object(at: index)
                    let id = stableID(asset.localIdentifier)
                    seen.insert(id)
                    if asset.mediaSubtypes.contains(.photoScreenshot) { screenshots.insert(id) }
                    // A photo analysed before and not edited since is reused as it is.
                    if let stored = known[id], stored == asset.modificationDate?.timeIntervalSinceReferenceDate {
                        continue
                    }
                    todo.append(index)
                }
                var batch: [Shot] = []
                var inCloud: [Int] = []
                var skipped = 0
                var analysed = 0
                var fetchSeconds = 0.0
                var analysisSeconds = 0.0
                do {
                    // Photos stored on the iPhone come first. Photos only in iCloud wait for a second
                    // pass, so a slow download never holds up the rest of the library.
                    for network in [false, true] where !pausing {
                        let indices = network ? inCloud : todo
                        guard !indices.isEmpty else { continue }
                        // Downloads heat the iPhone, so fewer run at once.
                        let width = network ? ScanWorker.cloudWidth : ScanWorker.width
                        try await withThrowingTaskGroup(of: ScanWorker.Outcome.self) { group in
                            var next = 0
                            var done = 0
                            func start() {
                                let index = indices[next]
                                let asset = assets.object(at: index)
                                group.addTask { await ScanWorker.analyse(asset, index: index, network: network) }
                                next += 1
                            }
                            while next < min(width, indices.count) { start() }
                            while let outcome = try await group.next() {
                                try Task.checkCancellation()
                                done += 1
                                fetchSeconds += outcome.fetch
                                analysisSeconds += outcome.analysis
                                switch outcome.result {
                                case .success(let shot):
                                    batch.append(shot)
                                    analysed += 1
                                case .failure(let error) where error is PhotoLibrary.NotDownloaded:
                                    inCloud.append(outcome.index)
                                case .failure where pausing:
                                    break
                                case .failure(let error) where error is CancellationError:
                                    throw CancellationError()
                                case .failure:
                                    skipped += 1
                                }
                                if batch.count >= Self.checkpointSize {
                                    try database.save(batch)
                                    batch.removeAll()
                                }
                                activity =
                                    network
                                    ? "Downloading from iCloud · \(done) of \(indices.count)"
                                    : "Finding similar photos · \(done) of \(indices.count)"
                                if pausing {
                                    // Photos still in flight are dropped; the next scan reads them.
                                    group.cancelAll()
                                    activity = "Pausing · sorting the photos read so far"
                                } else if next < indices.count {
                                    start()
                                }
                            }
                        }
                    }
                    // Videos need no preview or analysis: only their length and size.
                    var newVideos: [Int] = []
                    for index in 0..<videos.count {
                        let asset = videos.object(at: index)
                        let id = stableID(asset.localIdentifier)
                        seen.insert(id)
                        if let stored = known[id], stored == asset.modificationDate?.timeIntervalSinceReferenceDate {
                            continue
                        }
                        newVideos.append(index)
                    }
                    for (done, index) in newVideos.enumerated() where !pausing {
                        try Task.checkCancellation()
                        batch.append(ScanWorker.quickShot(videos.object(at: index), label: "Video \(index + 1)"))
                        if batch.count >= Self.checkpointSize {
                            try database.save(batch)
                            batch.removeAll()
                            activity = "Reading videos · \(done + 1) of \(newVideos.count)"
                            await Task.yield()
                        }
                    }
                } catch is CancellationError {
                    // Keep what was analysed, so the next scan continues from here.
                    try? database.save(batch)
                    throw CancellationError()
                }
                try database.save(batch)
                try database.remove(except: seen)
                var shots = try await Task.detached(priority: .userInitiated) { try database.allShots() }.value
                try Task.checkCancellation()
                // Photos analysed before screenshots had their own section learn which they are.
                var marked: [Shot] = []
                for index in shots.indices where !shots[index].isVideo {
                    let screenshot = screenshots.contains(shots[index].id)
                    guard shots[index].screenshot != screenshot else { continue }
                    shots[index].screenshot = screenshot
                    marked.append(shots[index])
                }
                try database.save(marked)
                guard generation == scanID, !shots.isEmpty else {
                    throw AppFailure.message("Photos could not be loaded. Your previous review is unchanged.")
                }
                lastScan = ScanSummary(
                    photos: assets.count + videos.count, analysed: analysed, skipped: skipped, seconds: Date().timeIntervalSince(started),
                    fetchSeconds: fetchSeconds, analysisSeconds: analysisSeconds, inCloud: inCloud.count)
                let previous = groups
                let merged = await Task.detached(priority: .userInitiated) {
                    await PhotoGrouping.build(from: shots, previous: previous, level: level)
                }.value
                try Task.checkCancellation()
                guard generation == scanID else { return }
                groups = merged
                pending = []
                currentID = nil
                scanned = shots
                groupedCount = shots.count
                save()
                let referenced = Set(merged.flatMap(\.shots).map(\.id))
                await Task.detached(priority: .utility) { [previews] in
                    previews.removeOrphans(keeping: referenced)
                }.value
                // Home offers Continue with this count; the next scan reads only these.
                unscanned = pausing ? max(0, todo.count - analysed - skipped) : 0
                save()
                if pausing {
                    // Pausing was the person's choice, so it needs no alert.
                } else if skipped > 0 {
                    message =
                        "\(skipped) photos could not be downloaded and were skipped. Their originals were not changed."
                } else if groups.isEmpty {
                    message = "No similar photos were found. The photos Pixora checked are shown on Home."
                }
                if let added {
                    let note = Self.addedMessage(added: added, newGroups: pendingGroups.count - waitingBefore)
                    message = message.map { note + "\n\n" + $0 } ?? note
                }
                measureSizes()
                if automatic && !pendingGroups.isEmpty { analyze(backend: backend, keepingMessage: true) }
            } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }
    func cancelScan() { scanTask?.cancel() }
    /// Pauses the scan: the photos read so far are sorted into groups and sections at once, and
    /// Continue reads the rest. Progress lives in the scan database, so nothing waits in memory
    /// and the app may close in between.
    func pauseScan() {
        guard scanning else { return }
        pausing = true
        activity = "Pausing · sorting the photos read so far"
    }
    /// Forgets every scanned photo and group, so the next scan analyses the library from scratch.
    /// Photos themselves are not touched. Refused while a deletion still needs verifying,
    /// because its journal is the only record of what happened.
    func clearScan() {
        guard !scanning, !deleting else { return }
        guard pending.isEmpty else {
            message = "A previous deletion needs verification. Scan Photos again before clearing."
            return
        }
        pause()
        generation = UUID()
        do { try database?.removeAll() } catch {
            message = "The scanned photos could not be cleared. Try again."
            return
        }
        scanned = []
        groupedCount = nil
        unscanned = 0
        groups = []
        currentID = nil
        lastScan = nil
        failureCount = 0
        save()
        let previews = previews
        Task.detached(priority: .utility) { previews.removeOrphans(keeping: []) }
    }
    func pause() {
        analysisRun = UUID()
        analysisTask?.cancel()
        analysisTask = nil
        analyzing = false
        if !scanning { activity = nil }
    }
    private func appendMessage(_ text: String) {
        message = [message, text].compactMap { $0 }.joined(separator: "\n\n")
    }
    /// A scan passes `keepingMessage` so its skipped-photos notice is not lost to AI progress.
    func analyze(backend: String, keepingMessage: Bool = false) {
        guard !analyzing, !deleting, let url = URL(string: backend), let host = url.host,
            url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
        else {
            if !keepingMessage { message = nil }
            appendMessage("Set an HTTPS AI server in Settings. The simulator can use http://localhost:5173.")
            return
        }
        let run = generation
        let taskID = UUID()
        analysisRun = taskID
        analyzing = true
        failureCount = 0
        if !keepingMessage { message = nil }
        analysisTask = Task {
            defer {
                if generation == run && analysisRun == taskID {
                    analyzing = false
                    activity = nil
                }
            }
            var lastFailure: String?
            for id in pendingGroups.filter({ !$0.isDemo && $0.shots.count > 1 && $0.ai == nil }).map(\.id) {
                if Task.isCancelled || generation != run || analysisRun != taskID { return }
                guard let group = groups.first(where: { $0.id == id && !$0.reviewed }) else { continue }
                activity = "AI is comparing \(group.title)"
                do {
                    let result = try await AIClient(baseURL: url, session: session).compare(group.shots) {
                        [previews] shot in
                        try previews.data(for: shot)
                    }
                    try Task.checkCancellation()
                    guard generation == run, analysisRun == taskID,
                        let index = groups.firstIndex(where: { $0.id == id && !$0.reviewed })
                    else { continue }
                    groups[index].bestID = result.bestShotId
                    groups[index].ai = result
                    if !groups[index].manuallyEdited { groups[index].kept = [result.bestShotId] }
                    save()
                } catch is CancellationError { return } catch {
                    if Task.isCancelled { return }
                    failureCount += 1
                    if (error as? AIRequestFailure)?.stopsQueue == true {
                        appendMessage(error.localizedDescription)
                        return
                    }
                    lastFailure = error.localizedDescription
                }
            }
            if let lastFailure {
                appendMessage(
                    "AI could not compare \(failureCount) of the groups. Successful AI picks have been saved.\n\n"
                        + lastFailure)
            }
        }
    }
    /// Decides a group: the kept photos stay, and the extras wait on Home with other decided
    /// groups to be deleted together. Keeping every photo finishes the group at once; keeping
    /// none clears the whole group.
    func queue(groupID: String, kept: Set<String>) {
        guard !deleting, let index = groups.firstIndex(where: { $0.id == groupID && $0.needsReview }),
            kept.isSubset(of: Set(groups[index].shots.map(\.id)))
        else { return }
        let kept = kept.union(groups[index].protectedIDs)
        groups[index].kept = kept
        if kept.count == groups[index].shots.count {
            groups[index].reviewed = true
        } else {
            groups[index].queuedAt = Date()
        }
        // From the group's own screen, go straight to the next group; from Home, stay on Home.
        if currentID == groupID { moveOn(from: index) }
        save()
    }

    /// Keeps the suggested photo in every group still waiting for review and queues the rest,
    /// in the order the groups are shown. Returns how many groups were decided.
    @discardableResult func queueAllSuggestions() -> Int {
        guard !deleting else { return 0 }
        let start = Date()
        var count = 0
        for index in groups.indices where groups[index].needsReview {
            groups[index].kept = groups[index].protectedIDs.union([groups[index].bestID])
            groups[index].queuedAt = start.addingTimeInterval(Double(count) / 1000)
            count += 1
        }
        if count > 0 {
            currentID = nil
            save()
        }
        return count
    }

    /// Groups that are finished: their extras are deleted, or every photo was kept.
    var doneGroups: [PhotoGroup] { groups.filter(\.reviewed) }

    /// Opens a decided or finished group again with its earlier choice, so it can be changed.
    /// `kept` restores the choice from before a decision, for Undo; `open` shows the group's screen.
    func reopen(groupID: String, kept: Set<String>? = nil, open: Bool = true) {
        guard !deleting, let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        if groups[index].cleanup != nil { return unqueue(groupID: groupID) }
        groups[index].queuedAt = nil
        groups[index].reviewed = false
        if let kept { groups[index].kept = kept.union(groups[index].protectedIDs) }
        if open && groups[index].needsReview { currentID = groupID }
        save()
    }

    /// Leaves the open group undecided and opens the next one.
    func skip(groupID: String) {
        guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        moveOn(from: index)
    }

    private func moveOn(from index: Int) {
        history.removeAll { $0 == groups[index].id }
        history.append(groups[index].id)
        let remaining = Array(groups.dropFirst(index + 1)) + Array(groups.prefix(index))
        currentID = remaining.first(where: \.needsReview)?.id
    }

    /// The group Back reopens: the last one decided or skipped whose photos are all still there.
    var previousID: String? {
        history.last { id in groups.contains { $0.id == id && $0.shots.count > 1 } }
    }

    /// Reopens the previous group with its earlier choice, so it can be changed.
    func goBack() {
        guard !deleting else { return }
        while let id = history.popLast() {
            // Check before changing anything: a group that could not be reviewed again keeps its state.
            guard let index = groups.firstIndex(where: { $0.id == id }), groups[index].shots.count > 1,
                !groups[index].clearable.isEmpty
            else { continue }
            groups[index].queuedAt = nil
            groups[index].reviewed = false
            currentID = id
            save()
            return
        }
    }

    /// Puts a decided group back for review, before its extras are deleted.
    func unqueue(groupID: String) {
        guard !deleting, let index = groups.firstIndex(where: { $0.id == groupID && $0.queued }) else { return }
        groups[index].queuedAt = nil
        dropIdleCleanup()
        save()
    }

    /// The decided groups that fit in one deletion, oldest first. A group larger than the limit
    /// still goes on its own, so it is never stuck.
    var nextBatch: [PhotoGroup] {
        var batch: [PhotoGroup] = []
        var photos = 0
        for group in queuedGroups {
            let count = group.extras.count
            if !batch.isEmpty && photos + count > Self.maxBatch { break }
            batch.append(group)
            photos += count
        }
        return batch
    }

    /// Deletes the extras of `nextBatch` with one Photos confirmation and returns how many
    /// photos were deleted. The journal is on disk before Photos is asked.
    @discardableResult func deleteQueued() async throws -> Int {
        guard pending.isEmpty else {
            throw AppFailure.message("A previous deletion needs verification. Scan Photos again before continuing.")
        }
        guard !deleting else { return 0 }
        let batch = nextBatch
        guard !batch.isEmpty else { return 0 }
        pause()
        deleting = true
        defer { deleting = false }
        let real = batch.filter { !$0.isDemo }
        if !real.isEmpty {
            pending = real.map { PendingDeletion(groupID: $0.id, kept: $0.kept, removed: $0.extras.map(\.id)) }
            do { try await persist() } catch {
                pending = []
                throw error
            }
            do { try await PhotoLibrary.delete(real.map { ($0, $0.extras) }) } catch {
                pending = []
                save()
                throw error
            }
        }
        var deleted = 0
        var freed: Int64 = 0
        var gone = Set<String>()
        for group in batch {
            guard let index = groups.firstIndex(where: { $0.id == group.id }) else { continue }
            let extras = groups[index].extras
            gone.formUnion(extras.map(\.id))
            deleted += extras.count
            freed += extras.bytes
            for shot in extras { previews.remove(id: shot.id) }
            history.removeAll { $0 == group.id }
            if group.kept.isEmpty {
                groups.remove(at: index)
                continue
            }
            groups[index].shots.removeAll { !group.kept.contains($0.id) }
            if !group.kept.contains(groups[index].bestID), let first = groups[index].shots.first {
                groups[index].bestID = first.id
                groups[index].ai = nil
            }
            groups[index].reviewed = true
        }
        pending = []
        forget(gone)
        if !real.isEmpty {
            cleared.photos += deleted
            cleared.bytes += freed
        }
        lastDeletion = DeletionSummary(photos: deleted, groups: batch.count, bytes: freed, demo: real.isEmpty)
        do { try await persist() } catch {
            message =
                "The Photos change finished, but review progress could not be saved. Reopen the app to recover it."
        }
        return deleted
    }

    /// The folder holds re-creatable previews, and review state that only makes sense with them.
    /// The flag can be lost when a folder is restored or moved, so it is set on every launch.
    private func excludeFromBackup() {
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
    func recover() {
        guard !pending.isEmpty else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            message = "Allow Photos access to recover the previous review before scanning again."
            return
        }
        // Limited permission can hide assets: only infer a completed deletion
        // with full access. Otherwise require a fresh user-authorized scan.
        guard status == .authorized else {
            message = "A previous deletion needs verification. Scan your accessible Photos again before continuing."
            return
        }
        let ids = pending.compactMap { entry in groups.first { $0.id == entry.groupID } }
            .flatMap { $0.shots.compactMap(\.assetIdentifier) }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var present = Set<String>()
        found.enumerateObjects { asset, _, _ in present.insert(stableID(asset.localIdentifier)) }
        resolvePending(present: present)
    }
    /// Applies the journal once PhotoKit has said which of the groups' photos still exist.
    func resolvePending(present: Set<String>) {
        guard !pending.isEmpty else { return }
        forget(Set(pending.flatMap(\.removed)).subtracting(present))
        for entry in pending {
            guard let index = groups.firstIndex(where: { $0.id == entry.groupID }) else { continue }
            groups[index].shots.removeAll { entry.removed.contains($0.id) && !present.contains($0.id) }
            if groups[index].shots.isEmpty {
                groups.remove(at: index)
                continue
            }
            if !groups[index].shots.contains(where: { $0.id == groups[index].bestID }),
                let first = groups[index].shots.first
            {
                groups[index].bestID = first.id
                groups[index].ai = nil
            }
            groups[index].kept = entry.kept.intersection(present)
            let done = entry.removed.allSatisfy { !present.contains($0) }
            groups[index].reviewed = done
            if !done { groups[index].queuedAt = nil }
        }
        pending = []
        dropIdleCleanup()
        save()
        previews.removeOrphans(keeping: Set(groups.flatMap(\.shots).map(\.id)))
    }
}

// MARK: Clean-up sections

extension LibraryStore {
    /// Photos and videos the section offers, in its order: protected ones, ones kept on purpose
    /// and ones already picked are left out. Blurry and dark photos only count when no similar
    /// photo can replace them; those are cleared in their group.
    func candidates(_ kind: CleanupKind) -> [Shot] {
        let picked = Set(groups.filter { $0.cleanup != nil }.flatMap(\.shots).map(\.id))
        let open = scanned.filter { !$0.protected && !keptInCleanup.contains($0.id) && !picked.contains($0.id) }
        switch kind {
        case .screenshots:
            return open.filter { !$0.isVideo && $0.screenshot == true }
                .sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
        case .videos:
            return open.filter(\.isVideo).sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        case .lowQuality:
            let grouped = Set(groups.filter { $0.cleanup == nil && $0.shots.count > 1 }.flatMap(\.shots).map(\.id))
            return open.filter { LowQuality.isPoor($0) && !grouped.contains($0.id) }
                .sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }
        }
    }

    /// How many photos of this kind were kept on purpose, so they can be shown again.
    func keptCount(_ kind: CleanupKind) -> Int {
        let ids = keptInCleanup
        guard !ids.isEmpty else { return 0 }
        return scanned.filter { ids.contains($0.id) && kind.matches($0) }.count
    }

    /// Moves the chosen photos of a section to Ready to clear, where they are deleted together
    /// with the decided groups. Nothing is deleted yet.
    func clear(_ ids: Set<String>, in kind: CleanupKind) {
        guard !deleting, !ids.isEmpty else { return }
        let chosen = candidates(kind).filter { ids.contains($0.id) }
        guard let first = chosen.first else { return }
        if let index = groups.firstIndex(where: { $0.cleanup == kind && $0.queued }) {
            groups[index].shots += chosen
        } else {
            groups.removeAll { $0.cleanup == kind }
            groups.append(
                PhotoGroup(
                    id: "cleanup-\(kind.rawValue)", title: kind.title, shots: chosen, bestID: first.id, kept: [],
                    queuedAt: Date(), cleanup: kind))
        }
        save()
    }

    /// Keeps the chosen photos: they stay in Photos and stop showing in their section.
    func keep(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        keptInCleanup.formUnion(ids)
        save()
    }

    /// Shows the photos kept on purpose in this section again.
    func showKeptAgain(_ kind: CleanupKind) {
        let ids = Set(scanned.filter { keptInCleanup.contains($0.id) && kind.matches($0) }.map(\.id))
        keptInCleanup.subtract(ids)
        save()
    }

    /// A clean-up pick exists only while it waits to be deleted.
    func dropIdleCleanup() {
        groups.removeAll { $0.cleanup != nil && (!$0.queued || $0.shots.isEmpty) }
    }

    /// Forgets photos that were deleted, so no section or regroup shows them again.
    func forget(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let wasGrouped = groupedCount == scanned.count
        scanned.removeAll { ids.contains($0.id) }
        if wasGrouped { groupedCount = scanned.count }
        keptInCleanup.subtract(ids)
        try? database?.remove(ids: ids)
    }

    /// After the person changes access in Settings, Home shows the right option at once.
    func refreshAccess() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited { limited = status == .limited }
        // Photos deleted in the Photos app while Pixora was in the background disappear here too.
        measureSizes()
    }
}

extension CleanupKind {
    func matches(_ shot: Shot) -> Bool {
        switch self {
        case .screenshots: !shot.isVideo && shot.screenshot == true
        case .videos: shot.isVideo
        case .lowQuality: LowQuality.isPoor(shot)
        }
    }
}

extension LibraryStore {
    /// What a scan after adding photos found, so adding photos never looks like nothing happened.
    static func addedMessage(added: Int, newGroups: Int) -> String {
        let photos = added == 1 ? "1 photo" : "\(added) photos"
        if newGroups > 0 {
            return "Added \(photos). \(newGroups) new \(newGroups == 1 ? "group" : "groups") to review."
        }
        return "Added \(photos). None of them has a similar photo among the ones Pixora can see, so there is nothing new to review."
    }
}

struct ScanSummary: Sendable, Equatable {
    let photos: Int
    let analysed: Int
    let skipped: Int
    let seconds: TimeInterval
    /// Time spent reading previews from Photos and analysing them, added up over all photos.
    /// Photos are read in parallel, so these sums can be longer than `seconds`.
    var fetchSeconds: TimeInterval = 0
    var analysisSeconds: TimeInterval = 0
    /// Photos that were only in iCloud and had to be downloaded.
    var inCloud: Int = 0

    /// What a tester needs: how many photos and how long, plus any that were skipped.
    var shortText: String {
        let duration = Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
        var text = "Last scan: \(photos.formatted()) photos in \(duration)"
        if skipped > 0 { text += ". \(skipped) could not be read." }
        return text
    }
    var text: String {
        let duration = Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.minutes, .seconds], width: .narrow))
        var parts = ["Last scan: \(photos) photos, \(analysed) analysed in \(duration)"]
        if seconds > 0, analysed > 0 {
            parts.append(String(format: "%.1f photos/s", Double(analysed) / seconds))
        }
        let busy = fetchSeconds + analysisSeconds
        if busy > 0 {
            parts.append("reading \(Int((fetchSeconds / busy * 100).rounded()))%, analysis \(Int((analysisSeconds / busy * 100).rounded()))%")
        }
        if inCloud > 0 { parts.append("\(inCloud) from iCloud") }
        if skipped > 0 { parts.append("\(skipped) skipped") }
        return parts.joined(separator: ", ")
    }
}

/// Reads and analyses one photo. Runs off the main actor, several at a time.
enum ScanWorker {
    /// Photos analysed at the same time. Vision and Photos each use their own threads,
    /// so a few in flight keep both busy without holding many previews in memory.
    static let width = 4
    /// Photos downloaded from iCloud at the same time. Lower, because downloads and decoding
    /// full photos keep the radio and processor busy and warm the iPhone.
    static let cloudWidth = 2

    struct Outcome: Sendable {
        let index: Int
        let result: Result<Shot, Error>
        let fetch: TimeInterval
        let analysis: TimeInterval
    }

    /// A screenshot or video, read without a preview: they are not compared with other photos,
    /// so they need no feature print or quality signals.
    static func quickShot(_ asset: PHAsset, label: String) -> Shot {
        let aspect = asset.pixelHeight > 0 ? Double(asset.pixelWidth) / Double(asset.pixelHeight) : 1
        var shot = Shot(
            id: stableID(asset.localIdentifier), assetIdentifier: asset.localIdentifier, label: label,
            created: asset.creationDate, modified: asset.modificationDate,
            signature: PhotoSignature(hash: 0, colors: [], aspect: aspect, sharpness: 0), demoImage: nil)
        let resources = PHAssetResource.assetResources(for: asset)
        shot.bytes = PhotoSizes.bytes(resources)
        shot.favorite = asset.isFavorite
        shot.edited = PhotoSizes.isEdited(resources)
        if asset.mediaType == .video {
            shot.duration = asset.duration
        } else {
            shot.screenshot = asset.mediaSubtypes.contains(.photoScreenshot)
        }
        return shot
    }

    static func analyse(_ asset: PHAsset, index: Int, network: Bool) async -> Outcome {
        if asset.mediaSubtypes.contains(.photoScreenshot) {
            return Outcome(index: index, result: .success(quickShot(asset, label: "Screenshot \(index + 1)")), fetch: 0, analysis: 0)
        }
        let begun = Date()
        var read = begun
        do {
            let preview = try await PhotoLibrary.preview(asset, side: PhotoAnalyzer.side, network: network)
            read = Date()
            try Task.checkCancellation()
            let signature = try PhotoSignature.make(preview)
            let analysis = await PhotoAnalyzer.analyze(preview)
            let features = ShotFeatures(
                printData: analysis.print.map(ShotFeatures.encode), printRevision: analysis.revision,
                burstID: asset.burstIdentifier,
                location: asset.location.map {
                    ShotFeatures.Location(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
                }, quality: analysis.quality)
            var shot = Shot(
                id: stableID(asset.localIdentifier), assetIdentifier: asset.localIdentifier, label: "Photo \(index + 1)",
                created: asset.creationDate, modified: asset.modificationDate, signature: signature, demoImage: nil,
                features: features)
            let resources = PHAssetResource.assetResources(for: asset)
            shot.bytes = PhotoSizes.bytes(resources)
            shot.screenshot = false
            shot.favorite = asset.isFavorite
            shot.edited = PhotoSizes.isEdited(resources)
            return Outcome(
                index: index, result: .success(shot), fetch: read.timeIntervalSince(begun),
                analysis: Date().timeIntervalSince(read))
        } catch {
            let now = Date()
            return Outcome(
                index: index, result: .failure(error), fetch: (read == begun ? now : read).timeIntervalSince(begun),
                analysis: read == begun ? 0 : now.timeIntervalSince(read))
        }
    }
}
