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
    @Published private(set) var pending: PendingDeletion?
    private var analysisTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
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
    var pendingGroups: [PhotoGroup] { groups.filter(\.needsReview) }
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
                pending = saved.pending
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
    }
    /// The review state without feature prints. Prints live in the database, and leaving them
    /// out keeps this file small enough to rewrite on every choice.
    private var savedState: SavedLibrary {
        SavedLibrary(
            groups: groups.map { group in
                var copy = group
                copy.shots = group.shots.map(\.withoutPrint)
                return copy
            }, pending: pending)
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
        }
    #endif
    func demo() {
        guard !deleting, !scanning else { return }
        // The journal is the only record of an unverified deletion, so it must not be replaced.
        guard pending == nil else {
            message = "A previous deletion needs verification. Scan Photos again before using demo photos."
            return
        }
        pause()
        generation = UUID()
        currentID = nil
        failureCount = 0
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
        guard !deleting, !scanning, pending == nil, !scanned.isEmpty, groups.first?.isDemo != true else { return }
        pause()
        let shots = scanned
        let previous = groups
        let scanID = generation
        Task {
            let merged = await Task.detached(priority: .userInitiated) {
                await PhotoGrouping.build(from: shots, previous: previous, level: level)
            }.value
            guard generation == scanID, !scanning, !deleting else { return }
            groups = merged
            currentID = nil
            save()
        }
    }
    func scan(automatic: Bool, backend: String, level: SimilarityLevel = .standard) {
        guard !deleting, !scanning else { return }
        pause()
        scanning = true
        message = nil
        failureCount = 0
        let scanID = UUID()
        generation = scanID
        scanTask = Task {
            defer {
                scanning = false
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
                guard assets.count > 0 else {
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
                for index in 0..<assets.count {
                    let asset = assets.object(at: index)
                    let id = stableID(asset.localIdentifier)
                    seen.insert(id)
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
                    for network in [false, true] {
                        let indices = network ? inCloud : todo
                        guard !indices.isEmpty else { continue }
                        try await withThrowingTaskGroup(of: ScanWorker.Outcome.self) { group in
                            var next = 0
                            var done = 0
                            func start() {
                                let index = indices[next]
                                let asset = assets.object(at: index)
                                group.addTask { await ScanWorker.analyse(asset, index: index, network: network) }
                                next += 1
                            }
                            while next < min(ScanWorker.width, indices.count) { start() }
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
                                if next < indices.count { start() }
                            }
                        }
                    }
                } catch is CancellationError {
                    // Keep what was analysed, so the next scan continues from here.
                    try? database.save(batch)
                    throw CancellationError()
                }
                try database.save(batch)
                try database.remove(except: seen)
                let shots = try await Task.detached(priority: .userInitiated) { try database.allShots() }.value
                try Task.checkCancellation()
                guard generation == scanID, !shots.isEmpty else {
                    throw AppFailure.message("Photos could not be loaded. Your previous review is unchanged.")
                }
                lastScan = ScanSummary(
                    photos: assets.count, analysed: analysed, skipped: skipped, seconds: Date().timeIntervalSince(started),
                    fetchSeconds: fetchSeconds, analysisSeconds: analysisSeconds, inCloud: inCloud.count)
                let previous = groups
                let merged = await Task.detached(priority: .userInitiated) {
                    await PhotoGrouping.build(from: shots, previous: previous, level: level)
                }.value
                try Task.checkCancellation()
                guard generation == scanID else { return }
                groups = merged
                pending = nil
                currentID = nil
                scanned = shots
                save()
                let referenced = Set(merged.flatMap(\.shots).map(\.id))
                await Task.detached(priority: .utility) { [previews] in
                    previews.removeOrphans(keeping: referenced)
                }.value
                if skipped > 0 {
                    message =
                        "\(skipped) photos could not be downloaded and were skipped. Their originals were not changed."
                } else if groups.isEmpty {
                    message = "No similar photos were found. The photos Pixora checked are shown on Home."
                }
                if automatic && !pendingGroups.isEmpty { analyze(backend: backend, keepingMessage: true) }
            } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }
    func cancelScan() { scanTask?.cancel() }
    /// Forgets every scanned photo and group, so the next scan analyses the library from scratch.
    /// Photos themselves are not touched. Refused while a deletion still needs verifying,
    /// because its journal is the only record of what happened.
    func clearScan() {
        guard !scanning, !deleting else { return }
        guard pending == nil else {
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
    func finish(groupID: String, kept: Set<String>) async throws {
        guard pending == nil else {
            throw AppFailure.message("A previous deletion needs verification. Scan Photos again before continuing.")
        }
        guard !deleting, let index = groups.firstIndex(where: { $0.id == groupID && !$0.reviewed }), !kept.isEmpty,
            kept.isSubset(of: Set(groups[index].shots.map(\.id)))
        else { throw AppFailure.message("Select at least one photo to keep.") }
        pause()
        deleting = true
        defer { deleting = false }
        var snapshot = groups[index]
        snapshot.kept = kept
        let extras = snapshot.shots.filter { !kept.contains($0.id) }
        if !extras.isEmpty && !snapshot.isDemo {
            pending = PendingDeletion(groupID: groupID, kept: kept, removed: extras.map(\.id))
            do { try await persist() } catch {
                pending = nil
                throw error
            }
            do { try await PhotoLibrary.delete(group: snapshot, removed: extras) } catch {
                pending = nil
                save()
                throw error
            }
            for shot in extras { previews.remove(id: shot.id) }
            groups[index].shots.removeAll { !kept.contains($0.id) }
            if !kept.contains(groups[index].bestID) {
                groups[index].bestID = groups[index].shots[0].id
                groups[index].ai = nil
            }
        }
        groups[index].kept = kept
        groups[index].reviewed = true
        pending = nil
        let remaining = Array(groups.dropFirst(index + 1)) + Array(groups.prefix(index))
        currentID = remaining.first(where: \.needsReview)?.id
        do { try await persist() } catch {
            message =
                "The Photos change finished, but review progress could not be saved. Reopen the app to recover it."
        }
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
        guard let pending, let index = groups.firstIndex(where: { $0.id == pending.groupID }) else { return }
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
        let ids = groups[index].shots.compactMap(\.assetIdentifier)
        let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var present = Set<String>()
        found.enumerateObjects { asset, _, _ in present.insert(stableID(asset.localIdentifier)) }
        resolvePending(present: present)
    }
    /// Applies the journal once PhotoKit has said which of the group's photos still exist.
    func resolvePending(present: Set<String>) {
        guard let pending, let index = groups.firstIndex(where: { $0.id == pending.groupID }) else { return }
        groups[index].shots.removeAll { pending.removed.contains($0.id) && !present.contains($0.id) }
        if !groups[index].shots.contains(where: { $0.id == groups[index].bestID }),
            let first = groups[index].shots.first
        {
            groups[index].bestID = first.id
            groups[index].ai = nil
        }
        groups[index].kept = pending.kept.intersection(present)
        groups[index].reviewed = !groups[index].kept.isEmpty && pending.removed.allSatisfy { !present.contains($0) }
        self.pending = nil
        save()
        previews.removeOrphans(keeping: Set(groups.flatMap(\.shots).map(\.id)))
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

    struct Outcome: Sendable {
        let index: Int
        let result: Result<Shot, Error>
        let fetch: TimeInterval
        let analysis: TimeInterval
    }

    static func analyse(_ asset: PHAsset, index: Int, network: Bool) async -> Outcome {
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
            let shot = Shot(
                id: stableID(asset.localIdentifier), assetIdentifier: asset.localIdentifier, label: "Photo \(index + 1)",
                created: asset.creationDate, modified: asset.modificationDate, signature: signature, demoImage: nil,
                features: features)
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
