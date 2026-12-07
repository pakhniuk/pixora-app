import Photos
import SwiftUI

/// Deleting decided photos through Photos, with the journal that makes it safe.
extension LibraryStore {
    /// What one Delete removes: whole decided groups, oldest first, up to `maxBatch` photos. A
    /// group with more extras than that, such as a large clean-up pick, goes in parts of
    /// `maxBatch`; the rest of it stays in Ready to clear for the next Delete.
    var nextBatch: [DeletionBatchItem] {
        var batch: [DeletionBatchItem] = []
        var photos = 0
        for group in queuedGroups {
            let extras = group.extras
            if batch.isEmpty && extras.count > Self.maxBatch {
                return [DeletionBatchItem(group: group, removed: Array(extras.prefix(Self.maxBatch)))]
            }
            if photos + extras.count > Self.maxBatch { break }
            batch.append(DeletionBatchItem(group: group, removed: extras))
            photos += extras.count
        }
        return batch
    }

    /// Deletes the extras of `nextBatch` with one Photos confirmation and returns how many
    /// photos were deleted. The journal is on disk before Photos is asked.
    @discardableResult func deleteQueued() async throws -> Int {
        guard pending.isEmpty else { throw AppFailure.message(unverifiedMessage) }
        guard !deleting else { return 0 }
        // A scan or regroup replaces the groups when it finishes, which would leave this
        // deletion's journal describing groups that no longer exist.
        guard !scanning, !regrouping else {
            throw AppFailure.message("Pixora is still sorting your photos. Delete once it finishes, or pause the scan.")
        }
        let batch = nextBatch
        guard !batch.isEmpty else { return 0 }
        pause()
        deleting = true
        defer { deleting = false }
        let real = batch.filter { !$0.group.isDemo }
        if !real.isEmpty {
            pending = real.map {
                PendingDeletion(groupID: $0.group.id, kept: $0.group.kept, removed: $0.removed.map(\.id))
            }
            do { try await persist() } catch {
                pending = []
                throw error
            }
            do { try await PhotoLibrary.delete(real.map { ($0.group, $0.removed) }) } catch {
                pending = []
                save()
                throw error
            }
        }
        var deleted = 0
        var freed: Int64 = 0
        var gone = Set<String>()
        for item in batch {
            let group = item.group
            guard let index = groups.firstIndex(where: { $0.id == group.id }) else { continue }
            let removedIDs = Set(item.removed.map(\.id))
            let removed = groups[index].shots.filter { removedIDs.contains($0.id) }
            gone.formUnion(removedIDs)
            deleted += removed.count
            freed += removed.bytes
            for shot in removed { previews.remove(id: shot.id) }
            // Part of a large group: the rest of its extras stay decided, for the next Delete.
            if removedIDs.count < groups[index].extras.count {
                groups[index].shots.removeAll { removedIDs.contains($0.id) }
                continue
            }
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

    /// What the person sees while a deletion waits to be verified, and what they can do.
    var unverifiedMessage: String {
        PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
            ? "A previous deletion needs verification. Scan Photos again before continuing."
            : "Pixora can check the previous deletion only with access to all photos. Allow Full Access in Settings, or put those photos back for review in Ready to clear."
    }

    /// Settles a deletion that was interrupted, for example when the app closed while Photos
    /// asked for confirmation. Only with full access: with limited access a photo Pixora cannot
    /// see may be hidden rather than deleted, so the journal waits.
    func recover() {
        guard !pending.isEmpty, !deleting else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized else {
            message =
                status == .limited
                ? unverifiedMessage
                : "Allow Photos access to recover the previous review before scanning again."
            return
        }
        let ids = pending.compactMap { entry in groups.first { $0.id == entry.groupID } }
            .flatMap { $0.shots.compactMap(\.assetIdentifier) }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var present = Set<String>()
        found.enumerateObjects { asset, _, _ in present.insert(stableID(asset.localIdentifier)) }
        resolvePending(present: present)
    }

    /// With limited access an interrupted deletion cannot be checked. The person can put its
    /// groups back for review instead: nothing is counted as deleted, nothing is deleted, and
    /// photos that really are gone drop out once Photos no longer lists them.
    func returnUnverified() {
        guard !pending.isEmpty, !deleting, !scanning else { return }
        for entry in pending {
            guard let index = groups.firstIndex(where: { $0.id == entry.groupID }) else { continue }
            groups[index].queuedAt = nil
            groups[index].reviewed = false
            if groups[index].cleanup == nil {
                let ids = Set(groups[index].shots.map(\.id))
                groups[index].kept = entry.kept.intersection(ids).union(groups[index].protectedIDs)
            }
        }
        pending = []
        dropIdleCleanup()
        save()
        measureSizes()
    }

    /// Applies the journal once PhotoKit has said which of the groups' photos still exist.
    /// Photos it confirms are gone count as cleared once, as after a Delete that finished.
    func resolvePending(present: Set<String>) {
        guard !pending.isEmpty else { return }
        var deleted = 0
        var freed: Int64 = 0
        for entry in pending {
            guard let group = groups.first(where: { $0.id == entry.groupID }) else { continue }
            let gone = group.shots.filter { entry.removed.contains($0.id) && !present.contains($0.id) }
            deleted += gone.count
            freed += gone.bytes
        }
        let groupCount = pending.count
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
            // A part of a large group leaves the rest of it decided, waiting for the next Delete.
            let left = groups[index].shots.contains { !groups[index].kept.contains($0.id) }
            groups[index].reviewed = done && !left
            if !done { groups[index].queuedAt = nil }
        }
        pending = []
        if deleted > 0 {
            cleared.photos += deleted
            cleared.bytes += freed
            UsageStats.deleted(deleted)
            lastDeletion = DeletionSummary(photos: deleted, groups: groupCount, bytes: freed, demo: false)
        }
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

/// One decided group in a Delete, with the photos this Delete removes from it: all of its
/// extras, or the first `LibraryStore.maxBatch` of a larger group.
struct DeletionBatchItem {
    let group: PhotoGroup
    let removed: [Shot]
}
