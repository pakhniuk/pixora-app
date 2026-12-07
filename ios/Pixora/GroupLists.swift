import SwiftUI

/// The two lists on Home: groups still to review, and groups that are done. Decided groups
/// wait in Ready to clear.
/// Screens pushed from Home.
enum HomeRoute: Hashable {
    case similar
    case cleanup(CleanupKind)
}

enum HomeList: String, CaseIterable, Identifiable {
    case review, done
    var id: Self { self }
}

struct StudioPendingGroupCard: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var deck: FlightDeck
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let group: PhotoGroup
    /// The marks made in Compare, kept while the person moves between groups.
    @Binding var draft: CompareDraft
    let compare: () -> Void
    /// Where each photo of the strip is on screen, so Keep suggested can fly the extras to the tray.
    @State private var frames: [String: CGRect] = [:]

    private var best: Shot { group.shots.first { $0.id == group.bestID } ?? group.shots[0] }
    private var extras: [Shot] { group.clearable.filter { $0.id != group.bestID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Button(action: openCompare) { summary.tapTarget() }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens Compare")
                .accessibilityIdentifier("group-\(group.id)")
            choosingStrip
            AdaptiveStack(spacing: 8) {
                Button(action: keepSuggested) {
                    Label("Keep suggested", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioPillButton(suggested: true))
                .accessibilityValue("\(extras.count) to clear")
                .accessibilityIdentifier("keep-suggested-\(group.id)")
                .accessibilityHint("Keeps the suggested photo and any favorites or edited photos")
                Button(action: openCompare) {
                    Label("Compare", systemImage: "square.on.square").frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioPillButton())
                .accessibilityIdentifier("review-\(group.id)")
            }
            .disabled(store.deleting || !store.pending.isEmpty)
        }
    }

    /// The extras fly to the tray while the card folds away; the decision is made at once.
    private func keepSuggested() {
        if !reduceMotion { deck.launch(extras.map { (shot: $0, from: frames[$0.id] ?? .zero) }) }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.4)) {
            store.queue(groupID: group.id, kept: [group.bestID])
        }
    }

    private func openCompare() {
        draft.prepare(for: group)
        compare()
    }

    /// Every photo of the group as equal squares, four to the width, the suggested one first so
    /// what Keep suggested keeps is always in view: a smaller group leaves grey space on the
    /// right, a larger one scrolls sideways. Tapping the strip works as Compare does.
    private var choosingStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(group.suggestedFirst) { shot in
                    tile(shot)
                        .containerRelativeFrame(.horizontal, count: 4, spacing: 6)
                }
            }
        }
        .contentMargins(6, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: openCompare)
        .allowsHitTesting(!store.deleting && store.pending.isEmpty)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.shots.count) photos")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens Compare")
        .accessibilityIdentifier("strip-\(group.id)")
    }

    private func tile(_ shot: Shot) -> some View {
        Color.studioChip
            .aspectRatio(1, contentMode: .fit)
            .overlay { PreviewImage(shot: shot, contentMode: .fill) }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            // The photos Keep suggested would clear are a little faded, so what stays stands out.
            .opacity(extras.contains { $0.id == shot.id } ? 0.6 : 1)
            // The suggested photo is outlined, so it is clear what Keep suggested keeps.
            .overlay {
                if shot.id == best.id {
                    RoundedRectangle(cornerRadius: 9).strokeBorder(Color.ink, lineWidth: 2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let symbol = shot.protected ? shot.protectionIcon : shot.id == best.id ? "checkmark" : nil {
                    Image(systemName: symbol).studioBadge()
                }
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                frames[shot.id] = $0
            }
    }

    static func outcome(photos: Int, clearing: Int, bytes: Int64) -> String {
        var text = "\(photos) photos · \(clearing) to clear"
        if bytes > 0 { text += " · \(PhotoSizes.text(bytes))" }
        return text
    }

    /// The date names the moment; the strip below already shows the photos, so no cover repeats them.
    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.name).font(.headline)
            // What Keep suggested does, before it is tapped: how many go and the space they free.
            Text(Self.outcome(photos: group.shots.count, clearing: extras.count, bytes: extras.bytes))
                .font(.caption).foregroundStyle(Color.muted)
            if !group.protectedIDs.isEmpty {
                Label("\(group.protectedIDs.count) always kept", systemImage: "heart")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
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
                Text(group.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(status).font(.subheadline).foregroundStyle(Color.muted).fixedSize(
                    horizontal: false, vertical: true)
                if group.queued && group.extras.bytes > 0 {
                    Text("Frees about \(PhotoSizes.text(group.extras.bytes))").font(.caption).foregroundStyle(
                        Color.muted)
                }
            }
            Spacer()
            if group.queued || group.shots.count > 1 {
                Button {
                    store.reopen(groupID: group.id)
                } label: {
                    Text(group.cleanup != nil ? "Put back" : group.queued ? "Change" : "Review again")
                }
                .buttonStyle(StudioPillButton()).disabled(store.deleting)
                .accessibilityIdentifier("reopen-\(group.id)")
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain).accessibilityIdentifier("status-\(group.id)")
    }
}

/// Finished groups: their extras are deleted, or every photo was kept.
struct GroupStatusList: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var limit = 50

    private var groups: [PhotoGroup] { store.doneGroups }

    var body: some View {
        if groups.isEmpty {
            Text("Groups whose extras are deleted, or where you kept every photo, appear here.")
                .font(.subheadline).foregroundStyle(Color.muted).accessibilityIdentifier("empty-done")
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

/// Similar photos lists groups a page at a time: a long plain stack would measure every card.
enum GroupPage {
    static let size = 30

    /// How many more cards Show more adds: the next page, or what is left.
    static func more(shown: Int, total: Int) -> Int { max(0, min(size, total - shown)) }
}
