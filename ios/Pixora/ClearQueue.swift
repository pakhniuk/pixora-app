import SwiftUI

/// Home's card for decided groups: their extras are deleted together, with one Photos
/// confirmation, instead of one confirmation per group.
struct QueuedCard: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var confirming = false
    @State private var showingList = false
    @State private var error: String?

    private var photos: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }
    private var batch: [PhotoGroup] { store.nextBatch }
    private var batchPhotos: Int { batch.map(\.extras.count).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Ready to clear", systemImage: "trash").font(.subheadline.weight(.semibold))
            Text(
                "\(photos) \(photos == 1 ? "photo" : "photos") from \(store.queuedGroups.count) \(store.queuedGroups.count == 1 ? "group" : "groups")"
            ).font(.title3.weight(.medium)).accessibilityIdentifier("queued-count")
            if store.queuedBytes > 0 {
                Text("Frees about \(PhotoSizes.text(store.queuedBytes))").font(.subheadline)
                    .foregroundStyle(Color.muted).accessibilityIdentifier("queued-size")
            }
            Button {
                confirming = true
            } label: {
                if store.deleting {
                    ProgressView()
                } else {
                    Text(
                        batchPhotos == photos
                            ? "Delete \(photos) \(photos == 1 ? "photo" : "photos")" : "Delete the first \(batchPhotos)"
                    )
                }
            }
            .buttonStyle(PrimaryButton(destructive: true)).disabled(store.deleting || !store.pending.isEmpty)
            .accessibilityIdentifier("delete-queued")
            Button {
                showingList = true
            } label: {
                Text("See what will be cleared").tapTarget()
            }.font(.subheadline)
            if batchPhotos < photos {
                Text("Photos deletes up to \(LibraryStore.maxBatch) at a time. The rest stay here for the next round.")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 22))
        .alert("Delete \(batchPhotos) \(batchPhotos == 1 ? "photo" : "photos")?", isPresented: $confirming) {
            Button("Delete", role: .destructive) {
                Task {
                    do { try await store.deleteQueued() } catch { self.error = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                batch.contains(where: \.isDemo)
                    ? "Demo only. Your photo library stays untouched."
                    : "Apple Photos asks you to confirm once. Deleted photos stay in Recently Deleted for 30 days. The photos you kept are not touched."
            )
        }
        .alert("Could not delete", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
        .sheet(isPresented: $showingList) { QueuedListView() }
    }
}

/// Every decided group with the photos it keeps and clears, so a choice can be undone.
struct QueuedListView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.queuedGroups) { group in
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 8) {
                                ForEach(group.shots) { shot in
                                    let kept = group.kept.contains(shot.id)
                                    PreviewImage(shot: shot, contentMode: .fill).frame(width: 72, height: 88).clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .opacity(kept ? 1 : 0.45)
                                        .overlay(alignment: .bottomTrailing) {
                                            Image(
                                                systemName: shot.protected
                                                    ? (shot.favorite == true
                                                        ? "heart.circle.fill" : "pencil.circle.fill")
                                                    : kept ? "checkmark.circle.fill" : "trash.circle.fill"
                                            )
                                            .foregroundStyle(kept ? Color.ink : .red).background(.white, in: Circle())
                                            .padding(4)
                                        }
                                        .accessibilityLabel(
                                            shot.protection.map { "\($0) photo, always kept" }
                                                ?? (kept ? "Kept photo" : "Photo to clear"))
                                }
                            }
                        }
                        Button(group.cleanup == nil ? "Put back for review" : "Put back") {
                            store.unqueue(groupID: group.id)
                        }
                    } header: {
                        Text(
                            group.kept.isEmpty
                                ? "\(group.title) · clear all \(group.extras.count)"
                                : "\(group.title) · keep \(group.kept.count), clear \(group.extras.count)")
                    }
                }
            }
            .navigationTitle("Ready to clear").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .overlay {
                if store.queuedGroups.isEmpty {
                    ContentUnavailableView("Nothing to clear", systemImage: "checkmark.circle")
                }
            }
        }
    }
}

/// Shown after a Delete: what was cleared, how much space it frees, and where the photos went.
struct DeletionSummaryView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let summary: DeletionSummary

    private var remaining: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "checkmark").font(.title.weight(.semibold)).frame(width: 64, height: 64)
                .background(Color.sage, in: RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Cleared \(summary.photos) \(summary.photos == 1 ? "photo" : "photos")")
                    .font(.largeTitle.weight(.medium)).tracking(-1).accessibilityIdentifier("summary-title")
                Text("from \(summary.groups) \(summary.groups == 1 ? "group" : "groups")")
                    .font(.title3).foregroundStyle(Color.muted)
            }
            if summary.bytes > 0 {
                Label("About \(PhotoSizes.text(summary.bytes)) freed", systemImage: "internaldrive")
                    .font(.headline).accessibilityIdentifier("summary-size")
            }
            if summary.demo {
                Text("Demo only. Your photo library stays untouched.").foregroundStyle(Color.muted)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "The photos are in Recently Deleted in Photos for 30 days, so you can still recover them. The space is freed once they leave it, or when you empty it yourself."
                    )
                    Button {
                        if let url = URL(string: "photos-redirect://") { openURL(url) }
                    } label: {
                        Label("Open Photos", systemImage: "photo.on.rectangle").frame(minHeight: 44)
                    }
                }
                .font(.subheadline).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
                if store.cleared.photos > summary.photos {
                    Text(
                        "Pixora has cleared \(store.cleared.photos) photos in total"
                            + (store.cleared.bytes > 0 ? ", about \(PhotoSizes.text(store.cleared.bytes))." : ".")
                    ).font(.subheadline).foregroundStyle(Color.muted).accessibilityIdentifier("summary-total")
                }
            }
            if remaining > 0 {
                Text("\(remaining) more \(remaining == 1 ? "photo is" : "photos are") ready to clear on Home.")
                    .font(.subheadline).foregroundStyle(Color.muted)
            }
            Spacer()
            Button("Done") { dismiss() }.buttonStyle(PrimaryButton()).accessibilityIdentifier("summary-done")
        }
        .padding(24).foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
        .presentationDetents([.large])
    }
}
