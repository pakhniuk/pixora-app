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
    private let session: URLSession
    private var stateURL: URL { directory.appendingPathComponent("library.json") }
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
        do {
            try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
            excludeFromBackup()
            if let data = try? Data(contentsOf: stateURL) {
                let saved = try JSONDecoder().decode(SavedLibrary.self, from: data)
                groups = saved.groups
                pending = saved.pending
            }
        } catch { message = "Your saved review could not be restored. Please scan Photos again." }
        if ProcessInfo.processInfo.arguments.contains("--demo") { demo() }
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-seed") { seedForUITests() }
        #endif
    }
    func data(_ shot: Shot) throws -> Data {
        if let name = shot.demoImage, let url = Bundle.main.url(forResource: name, withExtension: "jpg") {
            return try Data(contentsOf: url)
        }
        return try Data(contentsOf: directory.appendingPathComponent(shot.id + ".jpg"))
    }
    func image(_ shot: Shot) -> UIImage {
        (try? data(shot)).flatMap(UIImage.init(data:)) ?? UIImage(systemName: "photo")!
    }
    func persist() throws {
        try JSONEncoder().encode(SavedLibrary(groups: groups, pending: pending)).write(
            to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func save() {
        do { try persist() } catch { message = "Your changes could not be saved. Keep the app open and try again." }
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
                PhotoGroup(id: "seed-0", title: "Seeded group", shots: [shot("s1"), shot("s2")], bestID: "s1", kept: ["s1"]),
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
    func scan(automatic: Bool, backend: String) {
        guard !deleting, !scanning else { return }
        pause()
        scanning = true
        message = nil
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
                options.fetchLimit = 1000
                let assets = PHAsset.fetchAssets(with: .image, options: options)
                guard assets.count > 0 else {
                    throw AppFailure.message(
                        "No accessible photos yet. Choose photos in iPhone Settings, or try the demo.")
                }
                var clusters: [[Shot]] = []
                var skipped = 0
                for index in 0..<assets.count {
                    try Task.checkCancellation()
                    activity = "Finding similar photos · \(index + 1) of \(assets.count)"
                    let asset = assets.object(at: index)
                    do {
                        let preview = try await PhotoLibrary.preview(asset)
                        try Task.checkCancellation()
                        let id = stableID(asset.localIdentifier)
                        guard let jpeg = preview.jpegData(compressionQuality: 0.85) else {
                            throw AppFailure.message("Could not cache a preview.")
                        }
                        try jpeg.write(
                            to: directory.appendingPathComponent(id + ".jpg"),
                            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                        let signature = try PhotoSignature.make(preview)
                        let shot = Shot(
                            id: id, assetIdentifier: asset.localIdentifier, label: "Photo \(index + 1)",
                            created: asset.creationDate, modified: asset.modificationDate, signature: signature,
                            demoImage: nil)
                        if let match = clusters.firstIndex(where: { cluster in
                            cluster.allSatisfy { other in
                                let closeInTime =
                                    abs((shot.created ?? .distantPast).timeIntervalSince(other.created ?? .distantPast))
                                    < 600
                                return closeInTime && signature.matches(other.signature)
                            }
                        }) {
                            clusters[match].append(shot)
                        } else {
                            clusters.append([shot])
                        }
                    } catch is CancellationError { throw CancellationError() } catch { skipped += 1 }
                    await Task.yield()
                }
                try Task.checkCancellation()
                guard generation == scanID, !clusters.isEmpty else {
                    throw AppFailure.message("Photos could not be loaded. Your previous review is unchanged.")
                }
                groups = PhotoGrouping.merge(clusters: clusters, previous: groups)
                pending = nil
                currentID = nil
                save()
                removeOrphanPreviews()
                if skipped > 0 {
                    message =
                        "\(skipped) photos could not be downloaded and were skipped. Their originals were not changed."
                } else if groups.isEmpty {
                    message = "No similar photos were found, so there is nothing to review."
                }
                if automatic && !pendingGroups.isEmpty { analyze(backend: backend, keepingMessage: true) }
            } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }
    func cancelScan() { scanTask?.cancel() }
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
                    let result = try await AIClient(baseURL: url, session: session).compare(group.shots, imageData: data)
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
            try persist()
            do { try await PhotoLibrary.delete(group: snapshot, removed: extras) } catch {
                pending = nil
                save()
                throw error
            }
            for shot in extras {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(shot.id + ".jpg"))
            }
            groups[index].shots.removeAll { !kept.contains($0.id) }
            if !kept.contains(groups[index].bestID) {
                groups[index].bestID = groups[index].shots[0].id
                groups[index].ai = nil
            }
        }
        groups[index].kept = kept
        groups[index].reviewed = true
        pending = nil
        do { try persist() } catch {
            message =
                "The Photos change finished, but review progress could not be saved. Reopen the app to recover it."
        }
        let remaining = Array(groups.dropFirst(index + 1)) + Array(groups.prefix(index))
        currentID = remaining.first(where: \.needsReview)?.id
    }
    /// The folder holds re-creatable previews, and review state that only makes sense with them.
    /// The flag can be lost when a folder is restored or moved, so it is set on every launch.
    private func excludeFromBackup() {
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
    /// Removes cached previews that no remaining group shows, such as lone photos after a scan.
    private func removeOrphanPreviews() {
        let referenced = Set(groups.flatMap(\.shots).map(\.id))
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "jpg" {
            if !referenced.contains(file.deletingPathExtension().lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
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
        if !groups[index].shots.contains(where: { $0.id == groups[index].bestID }), let first = groups[index].shots.first {
            groups[index].bestID = first.id
            groups[index].ai = nil
        }
        groups[index].kept = pending.kept.intersection(present)
        groups[index].reviewed = !groups[index].kept.isEmpty && pending.removed.allSatisfy { !present.contains($0) }
        self.pending = nil
        save()
        removeOrphanPreviews()
    }
}
