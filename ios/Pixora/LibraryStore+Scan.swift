import Photos
import SwiftUI

/// Scanning Photos, regrouping, and keeping the scan in step with the library.
extension LibraryStore {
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
            // A deletion in progress or waiting to be verified describes the groups as they were.
            guard generation == scanID, !scanning, !deleting, pending.isEmpty else { return }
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
        regroup(level: savedLevel)
    }

    /// The similarity level chosen in Settings.
    var savedLevel: SimilarityLevel {
        UserDefaults.standard.string(forKey: "similarityLevel").flatMap(SimilarityLevel.init) ?? .standard
    }

    /// A check for new photos may run only after a real scan, with nothing else in progress, and
    /// never while a deletion needs verifying, because its journal describes the groups as they were.
    var canCheckNewPhotos: Bool {
        !scanned.isEmpty && pending.isEmpty && !deleting && !scanning && groups.first?.isDemo != true
    }

    /// Reads photos added since the last scan without asking for anything, and returns the IDs of
    /// photos read for the first time. Nil when the check could not run. Groups already decided
    /// stay as they are; new groups wait on Home.
    func checkNewPhotos() async -> Set<String>? {
        guard canCheckNewPhotos else { return nil }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        let before = Set(scanned.map(\.id))
        scan(automatic: false, backend: "", level: savedLevel, quiet: true)
        await scanTask?.value
        return Set(scanned.map(\.id)).subtracting(before)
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

    /// Regroups the last scan at a new similarity level. Finished groups whose photos are
    /// unchanged stay finished, and nothing is read from Photos.
    /// Each regroup has its own generation, so when the level changes again before grouping
    /// finishes, only the latest choice is applied. A choice made in review while grouping ran
    /// starts the grouping again from it, so no decision is lost.
    func regroup(level: SimilarityLevel) {
        guard !deleting, !scanning, pending.isEmpty, !scanned.isEmpty, groups.first?.isDemo != true else { return }
        pause()
        let shots = scanned
        let previous = groups
        let scanID = UUID()
        generation = scanID
        regroupID = scanID
        activity = "Finding similar photos"
        Task {
            let merged = await Task.detached(priority: .userInitiated) {
                await PhotoGrouping.build(from: shots, previous: previous, level: level)
            }.value
            guard generation == scanID else { return }
            regroupID = nil
            if activity == "Finding similar photos" { activity = nil }
            guard !scanning, !deleting, pending.isEmpty else { return }
            if Self.decisions(groups) != Self.decisions(previous) { return regroup(level: level) }
            // Clean-up picks made while grouping ran are kept.
            let similar = merged.filter { $0.cleanup == nil }
            groups = similar + PhotoGrouping.carryCleanup(groups, shots: shots, similar: similar)
            groupedCount = shots.count
            currentID = nil
            save()
        }
    }
    /// What the person decided in each similar group, to tell whether review changed meanwhile.
    static func decisions(_ groups: [PhotoGroup]) -> [String] {
        groups.filter { $0.cleanup == nil }.map {
            "\($0.id) \($0.kept.sorted()) \($0.queuedAt?.timeIntervalSince1970 ?? 0) \($0.reviewed)"
        }
    }

    /// `added` is how many photos the person just added to Pixora's limited access, so the scan
    /// can say what came of them. A `quiet` scan runs while Pixora is in the background: it reads
    /// only photos stored on the iPhone, shows no alerts and leaves an open group open.
    func scan(
        automatic: Bool, backend: String, level: SimilarityLevel = .standard, added: Int? = nil, quiet: Bool = false
    ) {
        guard !deleting, !scanning else { return }
        let waitingBefore = pendingGroups.count
        // A regroup still running is replaced by this scan, which groups everything again.
        regroupID = nil
        pause()
        scanCompletion = nil
        scanStartedAt = Date()
        scanning = true
        if !quiet { message = nil }
        failureCount = 0
        let scanID = UUID()
        generation = scanID
        pausing = false
        scanProgress = nil
        scanTask = Task {
            defer {
                scanning = false
                pausing = false
                activity = nil
                scanProgress = nil
            }
            do {
                let status = try await PhotoLibrary.authorize()
                limited = status == .limited
                photosAccessDenied = false
                // An interrupted deletion is settled first, and only from what Photos confirms.
                // With limited access it cannot be, so the scan leaves the groups and journal alone.
                if !pending.isEmpty {
                    if status == .authorized { recover() }
                    guard pending.isEmpty else { throw AppFailure.message(unverifiedMessage) }
                }
                guard let database else {
                    throw AppFailure.message("Pixora could not open its photo index. Restart the app and try again.")
                }
                let started = Date()
                // Listing the library reads every photo's details from Photos: off the main actor.
                let listing = try await Task.detached(priority: .userInitiated) {
                    try ScanListing.make(known: database.editDates())
                }.value
                let assets = listing.assets
                let videos = listing.videos
                guard assets.count + videos.count > 0 else {
                    throw AppFailure.message(
                        "No accessible photos yet. Choose photos in iPhone Settings, or try the demo.")
                }
                let seen = listing.seen
                let todo = listing.todo
                let screenshots = listing.screenshots
                var batch: [Shot] = []
                var inCloud: [Int] = []
                var skipped = 0
                var analysed = 0
                var fetchSeconds = 0.0
                var analysisSeconds = 0.0
                // Photos read in this scan, not counting those waiting for the iCloud pass.
                var finished = 0
                if !quiet {
                    scanProgress = ScanProgress.library(
                        photos: assets.count, toRead: todo.count, finished: 0, downloading: false)
                }
                do {
                    // Photos stored on the iPhone come first. Photos only in iCloud wait for a second
                    // pass, so a slow download never holds up the rest of the library.
                    for network in quiet ? [false] : [false, true] where !pausing {
                        let indices = network ? inCloud : todo
                        guard !indices.isEmpty else { continue }
                        // Downloads heat the iPhone, so fewer run at once.
                        let width = network ? ScanWorker.cloudWidth : ScanWorker.width
                        try await withThrowingTaskGroup(of: ScanWorker.Outcome?.self) { group in
                            var next = 0
                            var done = 0
                            func start() {
                                let index = indices[next]
                                let asset = assets.object(at: index)
                                group.addTask { await ScanWorker.analyse(asset, index: index, network: network) }
                                next += 1
                            }
                            // Pause answers at once: this watcher wakes the loop, which cancels the
                            // photos in flight instead of waiting for a slow iCloud download.
                            group.addTask { [weak self] in
                                while !Task.isCancelled {
                                    if await self?.pausing != false { return nil }
                                    try? await Task.sleep(for: .milliseconds(100))
                                }
                                return nil
                            }
                            while next < min(width, indices.count) { start() }
                            while let result = try await group.next() {
                                try Task.checkCancellation()
                                guard let outcome = result else {
                                    if pausing {
                                        group.cancelAll()
                                        activity = "Pausing · sorting the photos read so far"
                                    }
                                    continue
                                }
                                done += 1
                                finished += 1
                                fetchSeconds += outcome.fetch
                                analysisSeconds += outcome.analysis
                                switch outcome.result {
                                case .success(let shot):
                                    batch.append(shot)
                                    analysed += 1
                                case .failure(let error) where error is PhotoLibrary.NotDownloaded:
                                    inCloud.append(outcome.index)
                                    finished -= 1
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
                                scanProgress = ScanProgress.library(
                                    photos: assets.count, toRead: todo.count, finished: finished, downloading: network)
                                if pausing {
                                    // Photos still in flight are dropped; the next scan reads them.
                                    group.cancelAll()
                                    activity = "Pausing · sorting the photos read so far"
                                } else if next < indices.count {
                                    start()
                                } else if done == indices.count {
                                    // Every photo is read: stop the pause watcher so the pass ends.
                                    group.cancelAll()
                                }
                            }
                        }
                    }
                    // Videos need no preview or analysis: only their length and size.
                    let newVideos = listing.newVideos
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
                if !quiet && !pausing { activity = "Grouping similar photos" }
                let previous = groups
                let merged = await Task.detached(priority: .userInitiated) {
                    await PhotoGrouping.build(from: shots, previous: previous, level: level)
                }.value
                try Task.checkCancellation()
                // Delete waits for the scan, so nothing can be waiting for verification here; if
                // something is, the journal wins and these groups are not applied.
                guard generation == scanID, pending.isEmpty, !deleting else { return }
                // The time includes grouping, so it is the wait the person actually had.
                lastScan = ScanSummary(
                    photos: assets.count + videos.count, analysed: analysed, skipped: skipped,
                    seconds: Date().timeIntervalSince(started),
                    fetchSeconds: fetchSeconds, analysisSeconds: analysisSeconds, inCloud: inCloud.count)
                lastScanRecord = ScanRecord(
                    date: Date(), items: assets.count + videos.count, new: analysed, skipped: skipped)
                groups = merged
                if !quiet || !merged.contains(where: { $0.id == currentID && $0.needsReview }) { currentID = nil }
                scanned = shots
                groupedCount = shots.count
                save()
                if !quiet { UsageStats.scanFinished() }
                let referenced = Set(merged.flatMap(\.shots).map(\.id))
                await Task.detached(priority: .utility) { [previews] in
                    previews.removeOrphans(keeping: referenced)
                }.value
                // Home offers Continue with this count; the next scan reads only these.
                // A quiet scan leaves photos only in iCloud for the next scan the person starts.
                unscanned = pausing ? max(0, todo.count - analysed - skipped) : quiet ? inCloud.count : 0
                save()
                if pausing || quiet {
                    // Pausing was the person's choice, and a quiet scan runs while nobody is looking.
                } else if skipped > 0 {
                    message =
                        "\(skipped) photos could not be downloaded and were skipped. Their originals were not changed."
                } else if groups.isEmpty {
                    message = "No similar photos were found. The photos Pixora checked are shown on Home."
                }
                if let added, !quiet {
                    let note = Self.addedMessage(added: added, newGroups: pendingGroups.count - waitingBefore)
                    message = message.map { note + "\n\n" + $0 } ?? note
                }
                if !quiet && !pausing && message == nil { scanCompletion = scanID }
                measureSizes()
                if automatic && !pendingGroups.isEmpty { analyze(backend: backend, keepingMessage: true) }
            } catch is CancellationError {} catch {
                let status = await Task.detached { PHPhotoLibrary.authorizationStatus(for: .readWrite) }.value
                updateAccess(status)
                if !photosAccessDenied && !quiet { message = error.localizedDescription }
            }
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
        lastScanRecord = nil
        failureCount = 0
        save()
        let previews = previews
        Task.detached(priority: .utility) { previews.removeOrphans(keeping: []) }
    }
    /// After the person changes access in Settings, Home shows the right option at once.
    func refreshAccess() {
        updateAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        // Photos deleted in the Photos app while Pixora was in the background disappear here too.
        measureSizes()
    }

    private func updateAccess(_ status: PHAuthorizationStatus) {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--ui-test-photo-access-denied") {
                limited = false
                photosAccessDenied = true
                return
            }
            if arguments.contains("--demo") || arguments.contains("--ui-test-seed")
                || arguments.contains("--ui-test-empty") || arguments.contains("--ui-test-scanning")
            {
                // Synthetic cases never depend on the simulator's persistent Photos permission.
                return
            }
        #endif
        limited = status == .limited
        photosAccessDenied = status == .denied || status == .restricted
    }
}
