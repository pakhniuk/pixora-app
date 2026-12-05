import SwiftUI

/// Home's line for decided groups. It only opens Ready to clear: every deletion starts from
/// the photos themselves, so nobody deletes what they have not seen.
struct QueuedRow: View {
    @EnvironmentObject private var store: LibraryStore
    let open: () -> Void

    private var photos: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }

    var body: some View {
        // The whole row is the button, tinted pale yellow so waiting photos are noticed without
        // looking like a warning.
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "trash").font(.body)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(photos.formatted()) \(photos == 1 ? "photo" : "photos") to clear")
                        .font(.subheadline.weight(.semibold))
                        .contentTransition(.numericText(value: Double(photos)))
                    if store.queuedBytes > 0 {
                        Text(PhotoSizes.text(store.queuedBytes)).font(.caption).foregroundStyle(Color.butterMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    Text("Review")
                    Image(systemName: "chevron.right").font(.footnote)
                }
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.butterInk)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 44)
            .background(Color.butter, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(photos.formatted()) \(photos == 1 ? "photo" : "photos") to clear")
        .accessibilityValue(store.queuedBytes > 0 ? PhotoSizes.text(store.queuedBytes) : "")
        .accessibilityHint("Opens Ready to clear")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("review-queued")
    }
}

/// The bottom of Ready to clear: the one red action in the app. Photos asks once more before
/// anything is deleted, so Pixora adds no alert of its own.
struct DeleteBar: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var error: String?

    private var photos: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }
    private var batch: [PhotoGroup] { store.nextBatch }
    private var batchPhotos: Int { batch.map(\.extras.count).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task {
                    do { try await store.deleteQueued() } catch { self.error = error.localizedDescription }
                }
            } label: {
                if store.deleting {
                    HStack(spacing: 8) {
                        ProgressView().tint(.paper).accessibilityHidden(true)
                        Text("Deleting…")
                    }
                } else {
                    Text(
                        batchPhotos == photos
                            ? "Delete \(photos.formatted()) \(photos == 1 ? "photo" : "photos")"
                            : "Delete the first \(batchPhotos.formatted())"
                    )
                }
            }
            .buttonStyle(PrimaryButton(destructive: true)).disabled(store.deleting || !store.pending.isEmpty)
            .accessibilityIdentifier("delete-queued")
            Text(note).font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("delete-note")
            if !store.pending.isEmpty && !store.deleting {
                Label(
                    "A previous deletion needs verification. Scan Photos again before continuing.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption).foregroundStyle(Color.muted)
                .accessibilityIdentifier("queue-verification-needed")
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 4)
        .background(Color.paper)
        .alert("Could not delete", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
    }

    private var note: String {
        if batch.contains(where: \.isDemo) { return "Demo only. Your photo library stays untouched." }
        var parts: [String] = []
        if store.queuedBytes > 0 { parts.append("Frees about \(PhotoSizes.text(store.queuedBytes)).") }
        parts.append("Photos stay in Recently Deleted for 30 days.")
        if batchPhotos < photos {
            parts.append("Photos deletes up to \(LibraryStore.maxBatch) at a time; the rest stay here.")
        }
        return parts.joined(separator: " ")
    }
}

/// Every decided group with the photos it keeps and clears, so a choice can be undone.
struct QueuedListView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                    }.buttonStyle(StudioPillButton())
                }
                StudioHeading("Ready to clear")
                if store.queuedGroups.isEmpty {
                    StudioState(
                        symbol: "checkmark", title: "Nothing to clear",
                        detail: "Photos you select for removal appear here.")
                }
                ForEach(store.queuedGroups) { group in
                    queuedGroup(group)
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            if !store.queuedGroups.isEmpty { DeleteBar() }
        }
        .foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
        .onChange(of: store.lastDeletion != nil) { _, finished in
            if finished { dismiss() }
        }
    }

    private func queuedGroup(_ group: PhotoGroup) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
            Text(group.name).font(.headline).fixedSize(horizontal: false, vertical: true)
            // Only the photos that will go: the kept ones stay in Photos and need no second look here.
            Text(
                group.kept.isEmpty
                    ? "\(group.extras.count) to clear"
                    : "\(group.extras.count) to clear · keeping \(group.kept.count)"
            )
            .font(.subheadline).foregroundStyle(Color.muted)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(group.extras) { shot in
                        Color.studioChip
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { PreviewImage(shot: shot, contentMode: .fill) }
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .containerRelativeFrame(.horizontal, count: 4, spacing: 6)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Photo to clear")
                    }
                }
            }
            .scrollIndicators(.hidden)
            Button {
                store.unqueue(groupID: group.id)
            } label: {
                Text(group.cleanup == nil ? "Put back for review" : "Put back")
            }
            .buttonStyle(StudioPillButton()).disabled(store.deleting || !store.pending.isEmpty)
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
        ScrollView {
            summaryContent
                .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Done") { dismiss() }.buttonStyle(PrimaryButton()).accessibilityIdentifier("summary-done")
                .padding(.horizontal, 24).padding(.vertical, 12).background(Color.paper)
        }
        .foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private var summaryContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "checkmark").font(.title).frame(width: 64, height: 64)
                .background(Color.studioChip, in: RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                StudioHeading("Cleared \(summary.photos) \(summary.photos == 1 ? "photo" : "photos")")
                    .accessibilityIdentifier("summary-title")
                Text("from \(summary.groups) \(summary.groups == 1 ? "group" : "groups")")
                    .font(.title3).foregroundStyle(Color.muted)
            }
            if summary.bytes > 0 {
                Label("About \(PhotoSizes.text(summary.bytes)) in removed items", systemImage: "internaldrive")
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
        }
    }
}
