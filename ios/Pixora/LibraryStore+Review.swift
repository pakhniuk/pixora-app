import Photos
import SwiftUI

/// Deciding groups: keep, queue, skip, go back and put back.
extension LibraryStore {
    /// Favorites and edited photos are always kept. Adds them to every group not finished yet;
    /// a decided group left with nothing to clear is finished.
    func applyProtection() {
        var touched = false
        // A clean-up pick never holds a protected photo: it goes back to its section, unselected.
        for index in groups.indices
        where groups[index].cleanup != nil && groups[index].shots.contains(where: \.protected) {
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
    /// Decides a group: the kept photos stay, and the extras wait on Home with other decided
    /// groups to be deleted together. Keeping every photo finishes the group at once; keeping
    /// none clears the whole group.
    func queue(groupID: String, kept: Set<String>) {
        guard !reviewLocked, let index = groups.firstIndex(where: { $0.id == groupID && $0.needsReview }),
            kept.isSubset(of: Set(groups[index].shots.map(\.id)))
        else { return }
        let kept = kept.union(groups[index].protectedIDs)
        groups[index].kept = kept
        if kept.count == groups[index].shots.count {
            groups[index].reviewed = true
        } else {
            groups[index].queuedAt = Date()
        }
        if !groups[index].isDemo { UsageStats.decided(1) }
        // From the group's own screen, go straight to the next group; from Home, stay on Home.
        if currentID == groupID { moveOn(from: index) }
        save()
    }

    /// Keeps the suggested photo in every group still waiting for review and queues the rest,
    /// in the order the groups are shown. Returns how many groups were decided.
    @discardableResult func queueAllSuggestions() -> Int {
        guard !reviewLocked else { return 0 }
        let start = Date()
        var count = 0
        var own = 0
        // Changed on a copy and published once: one change per group made every screen redraw
        // and recount once per group on a large library.
        var updated = groups
        let positions = Dictionary(updated.indices.map { (updated[$0].id, $0) }) { first, _ in first }
        for id in pendingGroups.map(\.id) {
            guard let index = positions[id] else { continue }
            updated[index].kept = updated[index].protectedIDs.union([updated[index].bestID])
            updated[index].queuedAt = start.addingTimeInterval(Double(count) / 1000)
            count += 1
            if !updated[index].isDemo { own += 1 }
        }
        UsageStats.decided(own, keepAll: true)
        if count > 0 {
            groups = updated
            currentID = nil
            save()
        }
        return count
    }

    /// Groups that are finished: their extras are deleted, or every photo was kept.
    var doneGroups: [PhotoGroup] { derived.cached(\.doneGroups) { groups.filter(\.reviewed) } }

    /// Opens a decided or finished group again with its earlier choice, so it can be changed.
    /// `kept` restores the choice from before a decision, for Undo; `open` shows the group's screen.
    func reopen(groupID: String, kept: Set<String>? = nil, open: Bool = true) {
        guard !reviewLocked, let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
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
        // The next group in the order Home shows them, wrapping round to the start.
        let id = groups[index].id
        let order = PhotoGroup.reviewOrder(groups.filter { $0.needsReview || $0.id == id })
        let position = order.firstIndex { $0.id == id } ?? 0
        let remaining = Array(order.dropFirst(position + 1)) + Array(order.prefix(position))
        currentID = remaining.first(where: \.needsReview)?.id
    }

    /// The group Back reopens: the last one decided or skipped whose photos are all still there.
    var previousID: String? {
        history.last { id in groups.contains { $0.id == id && $0.shots.count > 1 } }
    }

    /// Reopens the previous group with its earlier choice, so it can be changed.
    func goBack() {
        guard !reviewLocked else { return }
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
    /// Keeps one photo out of a decided group in Ready to clear, after a closer look there. A
    /// similar group keeps it beside its other kept photos and counts as done once nothing is
    /// left to clear; a clean-up photo is kept as in its section. Waits while a deletion is
    /// being verified, since that rewrites groups.
    func spare(_ shotID: String, from groupID: String) {
        guard !reviewLocked,
            let index = groups.firstIndex(where: { $0.id == groupID && $0.queued }),
            groups[index].extras.contains(where: { $0.id == shotID })
        else { return }
        if groups[index].cleanup != nil {
            groups[index].shots.removeAll { $0.id == shotID }
            keptInCleanup.insert(shotID)
            dropIdleCleanup()
        } else {
            groups[index].kept.insert(shotID)
            if groups[index].extras.isEmpty { groups[index].reviewed = true }
        }
        save()
    }

    func unqueue(groupID: String) {
        guard !reviewLocked, let index = groups.firstIndex(where: { $0.id == groupID && $0.queued }) else { return }
        groups[index].queuedAt = nil
        dropIdleCleanup()
        save()
    }

}
