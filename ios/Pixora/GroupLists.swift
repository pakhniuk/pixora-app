import SwiftUI

/// The three lists on Home: groups still to review, groups decided and waiting to be cleared,
/// and groups that are done.
enum HomeList: String, CaseIterable, Identifiable {
    case review, decided, done
    var id: Self { self }
}

/// A decided or finished group, marked with a check, which can be opened again to change it.
struct GroupStatusCard: View {
    @EnvironmentObject private var store: LibraryStore
    let group: PhotoGroup

    private var status: String {
        if group.queued {
            return group.kept.isEmpty
                ? "Clear all \(group.extras.count)" : "Keep \(group.kept.count) · Clear \(group.extras.count)"
        }
        return group.shots.count == 1 ? "Kept 1" : "Kept all \(group.shots.count)"
    }

    var body: some View {
        AdaptiveStack(spacing: 14) {
            PreviewImage(shot: group.shots.first { $0.id == group.bestID } ?? group.shots[0], contentMode: .fill)
                .frame(width: 72, height: 88).clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.ink)
                        .background(.white, in: Circle()).padding(4)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(group.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(status).font(.subheadline).foregroundStyle(Color.muted).fixedSize(
                    horizontal: false, vertical: true)
                if group.queued && group.extras.bytes > 0 {
                    Text("Frees \(PhotoSizes.text(group.extras.bytes))").font(.caption).foregroundStyle(Color.muted)
                }
            }
            Spacer()
            if group.queued || group.shots.count > 1 {
                Button {
                    store.reopen(groupID: group.id)
                } label: {
                    Text(group.cleanup != nil ? "Put back" : group.queued ? "Change" : "Review again")
                        .tapTarget(width: 44)
                }
                .font(.subheadline.weight(.semibold)).disabled(store.deleting)
                .accessibilityIdentifier("reopen-\(group.id)")
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain).accessibilityIdentifier("status-\(group.id)")
    }
}

/// Decided or finished groups, newest decisions first for decided ones.
struct GroupStatusList: View {
    @EnvironmentObject private var store: LibraryStore
    let list: HomeList
    @State private var limit = 50

    private var groups: [PhotoGroup] {
        list == .decided ? store.queuedGroups.reversed() : store.doneGroups
    }

    var body: some View {
        if groups.isEmpty {
            Text(
                list == .decided
                    ? "Groups you decide appear here with a check until their extras are deleted."
                    : "Groups whose extras are deleted, or where you kept every photo, appear here."
            ).font(.subheadline).foregroundStyle(Color.muted).accessibilityIdentifier("empty-\(list.rawValue)")
        } else {
            LazyVStack(spacing: 12) {
                ForEach(groups.prefix(limit)) { GroupStatusCard(group: $0) }
                if groups.count > limit {
                    Button {
                        limit += 50
                    } label: {
                        Text("Show more").tapTarget()
                    }
                }
            }
        }
    }
}
