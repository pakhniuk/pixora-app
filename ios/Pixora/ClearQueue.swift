import SwiftUI

/// Home's line for decided groups. It only opens Ready to clear: every deletion starts from
/// the photos themselves, so nobody deletes what they have not seen.
struct QueuedRow: View {
    @EnvironmentObject private var store: LibraryStore
    let open: () -> Void

    private var photos: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }

    var body: some View {
        // The whole row is the button, in yellow so waiting photos are the next thing to see, with
        // the bin in the header the same colour.
        Button(action: open) {
            // Stacked at the largest text sizes, where a row broke words in the middle.
            AdaptiveStack(spacing: 12) {
                Image(systemName: "trash").font(.body.weight(.semibold))
                    .frame(width: 40, height: 40).background(Color.ink.opacity(0.1), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(photos.formatted()) \(photos == 1 ? "photo" : "photos") to clear")
                        .font(.headline)
                        .contentTransition(.numericText(value: Double(photos)))
                    if store.queuedBytes > 0 {
                        Text("Frees about \(PhotoSizes.text(store.queuedBytes))").font(.subheadline)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    Text("Review")
                    Image(systemName: "arrow.right").font(.subheadline.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 14).padding(.vertical, 14).frame(minHeight: 44)
            .background(Color.amber, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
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
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var error: String?

    private var photos: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }
    private var batch: [DeletionBatchItem] { store.nextBatch }
    private var batchPhotos: Int { batch.map(\.removed.count).reduce(0, +) }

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
                            ? "Delete \(MediaNoun.count(store.queuedGroups.flatMap(\.extras)))"
                            : "Delete the first \(batchPhotos.formatted())"
                    )
                }
            }
            .buttonStyle(PrimaryButton(destructive: true)).disabled(!store.canDelete)
            .accessibilityIdentifier("delete-queued")
            // At the largest sizes the note moves into the list, so the bar leaves room for it.
            if !textSize.isAccessibilitySize { DeleteNote() }
            if !store.pending.isEmpty && !store.deleting {
                Label(store.unverifiedMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("queue-verification-needed")
                if store.limited {
                    Button("Put back for review") { store.returnUnverified() }
                        .buttonStyle(StudioPillButton())
                        .accessibilityHint("Nothing is deleted. The photos wait for your choice again.")
                        .accessibilityIdentifier("queue-return-unverified")
                }
            } else if store.scanning || store.regrouping {
                Label("Delete waits until Pixora finishes sorting your photos.", systemImage: "hourglass")
                    .font(.caption).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("queue-waiting-for-scan")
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
}

/// What the next Delete frees and where the items go. Under Delete, or at the largest text
/// sizes at the top of Ready to clear.
struct DeleteNote: View {
    @EnvironmentObject private var store: LibraryStore

    private var photos: Int { store.queuedGroups.map(\.extras.count).reduce(0, +) }
    private var batch: [DeletionBatchItem] { store.nextBatch }
    private var batchPhotos: Int { batch.map(\.removed.count).reduce(0, +) }
    /// What this Delete frees, not the whole queue, so the number matches the confirmation.
    private var batchBytes: Int64 { batch.map(\.removed.bytes).reduce(0, +) }

    var body: some View {
        Text(note).font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("delete-note")
    }

    private var note: String {
        if batch.contains(where: \.group.isDemo) { return "Demo only. Your photo library stays untouched." }
        var parts: [String] = []
        if batchBytes > 0 { parts.append("Frees about \(PhotoSizes.text(batchBytes)).") }
        parts.append("Items stay in Recently Deleted for 30 days.")
        if batchPhotos < photos {
            let rest = photos - batchPhotos
            parts.append(
                "Up to \(LibraryStore.maxBatch) at a time; \(rest.formatted()) more \(rest == 1 ? "stays" : "stay") here for the next Delete."
            )
        }
        return parts.joined(separator: " ")
    }
}

/// Every decided group with the photos it keeps and clears, so a choice can be undone.
struct QueuedListView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    /// A photo opened from a group's strip, to check it at full size before Delete.
    @State private var looking: QueueLook?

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
                if textSize.isAccessibilitySize && !store.queuedGroups.isEmpty { DeleteNote() }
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
        .fullScreenCover(item: $looking) { look in
            QueuedPhotoView(groupID: look.groupID, startID: look.shotID).environmentObject(store)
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
                    ForEach(Array(group.extras.enumerated()), id: \.element.id) { position, shot in
                        Button {
                            looking = QueueLook(groupID: group.id, shotID: shot.id)
                        } label: {
                            Color.studioChip
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { PreviewImage(shot: shot, contentMode: .fill) }
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .containerRelativeFrame(.horizontal, count: 4, spacing: 6)
                        .accessibilityLabel(QueuedPhotoView.label(shot, position: position, of: group.extras.count))
                        .accessibilityHint("Opens it larger, where you can keep it")
                        .accessibilityIdentifier("queued-\(shot.id)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            Button {
                store.unqueue(groupID: group.id)
            } label: {
                Text(group.cleanup == nil ? "Put back for review" : "Put back")
            }
            .buttonStyle(StudioPillButton()).disabled(store.reviewLocked)
        }
    }

}

struct QueueLook: Identifiable {
    let groupID: String
    let shotID: String
    var id: String { "\(groupID)/\(shotID)" }
}

/// One photo from Ready to clear at full size, with the rest of its group a swipe away, so a
/// mistake can be corrected photo by photo instead of putting the whole group back.
struct QueuedPhotoView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let groupID: String
    let startID: String
    @State private var currentID: String?

    private var shots: [Shot] { store.groups.first { $0.id == groupID && $0.queued }?.extras ?? [] }

    var body: some View {
        let shots = shots
        let index = shots.firstIndex { $0.id == (currentID ?? startID) } ?? 0
        VStack(spacing: 14) {
            HStack {
                Text(shots.count > 1 ? "\((index + 1).formatted()) of \(shots.count.formatted()) to clear" : "To clear")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .accessibilityIdentifier("queued-photo-position")
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(StudioPillButton(onDark: true))
                    .accessibilityIdentifier("queued-photo-close")
            }
            if shots.indices.contains(index) {
                let shot = shots[index]
                TabView(selection: Binding(get: { shot.id }, set: { currentID = $0 })) {
                    ForEach(Array(shots.enumerated()), id: \.element.id) { position, item in
                        Group {
                            // A video plays before it is deleted, as in its clean-up section.
                            if item.isVideo && item.assetIdentifier != nil {
                                CleanupVideo(shot: item)
                            } else {
                                PreviewImage(shot: item)
                                    .accessibilityLabel(Self.label(item, position: position, of: shots.count))
                            }
                        }
                        .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .accessibilityIdentifier("queued-photo")
                Button("Keep this \(shot.isVideo ? "video" : "photo")") {
                    let next = shots.indices.contains(index + 1) ? shots[index + 1] : index > 0 ? shots[index - 1] : nil
                    store.spare(shot.id, from: groupID)
                    if let next { currentID = next.id } else { dismiss() }
                }
                .buttonStyle(PrimaryButton(onDark: true))
                .disabled(store.reviewLocked)
                .accessibilityIdentifier("queued-photo-keep")
                Text(shots.count > 1 ? "It stays in Photos. Swipe to check the others." : "It stays in Photos.")
                    .font(.caption).foregroundStyle(Color.studioMuted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .foregroundStyle(Color.paper)
        .background(Color.studioDark.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    /// Each item says which one it is and when it was taken, so VoiceOver tells them apart.
    static func label(_ shot: Shot, position: Int, of count: Int) -> String {
        var parts = ["\(shot.isVideo ? "Video" : "Photo") \(position + 1) of \(count) to clear"]
        if let created = shot.created { parts.append(created.formatted(date: .abbreviated, time: .omitted)) }
        if let duration = shot.duration {
            parts.append(
                Duration.seconds(duration.rounded()).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
        }
        return parts.joined(separator: ", ")
    }
}

/// Shown after a Delete: what was cleared, how much space it frees, and where the photos went.
struct DeletionSummaryView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let summary: DeletionSummary
    /// The size as it rolls up when the summary opens.
    @State private var shownBytes: Int64 = 0
    /// Set once the summary is on screen: the tick bounces and the phone gives a light tap.
    @State private var appeared = false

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
        .sensoryFeedback(.success, trigger: appeared) { _, new in new && !summary.demo }
        .task {
            shownBytes = LibrarySummary.rollStart(summary.bytes)
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.4)) { appeared = true }
            withAnimation(reduceMotion ? nil : .smooth(duration: 1.0).delay(0.15)) { shownBytes = summary.bytes }
        }
    }

    private var summaryContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            // A finished clean-up is the moment Pixora exists for, so it gets a little ceremony:
            // the tick lands, the size rolls up, and the phone taps once.
            Image(systemName: "checkmark").font(.title.weight(.semibold)).foregroundStyle(Color.sageInk)
                .frame(width: 64, height: 64)
                .background(Color.sage, in: RoundedRectangle(cornerRadius: 20))
                .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                .symbolEffect(.bounce, options: .nonRepeating, value: appeared && !reduceMotion)
                .accessibilityHidden(true)
            if summary.bytes > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    Text("≈ \(PhotoSizes.text(max(shownBytes, 1)))")
                        .scaledFont(48, weight: .semibold).monospacedDigit()
                        .contentTransition(.numericText(value: Double(shownBytes)))
                    Text("in removed items").font(.headline).foregroundStyle(Color.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("About \(PhotoSizes.text(summary.bytes)) in removed items")
                .accessibilityIdentifier("summary-size")
            }
            VStack(alignment: .leading, spacing: 6) {
                StudioHeading("Cleared \(summary.photos) \(summary.photos == 1 ? "photo" : "photos")", size: 28)
                    .accessibilityIdentifier("summary-title")
                Text("from \(summary.groups) \(summary.groups == 1 ? "group" : "groups")")
                    .font(.title3).foregroundStyle(Color.muted)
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
