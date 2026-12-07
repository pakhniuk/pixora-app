import Photos
import SwiftUI

/// Clean-up sections: screenshots, large videos, and blurry or dark photos.
extension LibraryStore {
    /// Photos and videos the section offers, in its order: protected ones, ones kept on purpose
    /// and ones already picked are left out. Blurry and dark photos only count when no similar
    /// photo can replace them; those are cleared in their group.
    func candidates(_ kind: CleanupKind) -> [Shot] {
        if let cached = derived.candidates[kind] { return cached }
        let value = findCandidates(kind)
        derived.candidates[kind] = value
        return value
    }

    private func findCandidates(_ kind: CleanupKind) -> [Shot] {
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
        guard !reviewLocked, !ids.isEmpty else { return }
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
