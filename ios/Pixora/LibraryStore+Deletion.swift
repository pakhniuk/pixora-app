import Photos
import SwiftUI

/// Deleting decided photos through Photos, with the journal that makes it safe.
extension LibraryStore {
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
            UsageStats.deleted(deleted)
        }
        lastDeletion = DeletionSummary(photos: deleted, groups: batch.count, bytes: freed, demo: real.isEmpty)
        do { try await persist() } catch {
            message =
                "The Photos change finished, but review progress could not be saved. Reopen the app to recover it."
        }
        return deleted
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
    /// Forgets photos that were deleted, so no section or regroup shows them again.
    func forget(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let wasGrouped = groupedCount == scanned.count
        scanned.removeAll { ids.contains($0.id) }
        if wasGrouped { groupedCount = scanned.count }
        keptInCleanup.subtract(ids)
        try? database?.remove(ids: ids)
    }
}
