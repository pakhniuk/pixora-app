import SwiftUI

struct ReviewView: View {
    @EnvironmentObject private var store: LibraryStore
    let group: PhotoGroup
    @State private var previewID: String?
    @State private var compare = false
    @State private var clearingAll = false
    @State private var zooming = false
    @Environment(\.dynamicTypeSize) private var textSize
    private var shot: Shot { group.shots.first { $0.id == (previewID ?? group.bestID) } ?? group.shots[0] }
    private var best: Shot { group.shots.first { $0.id == group.bestID } ?? group.shots[0] }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button {
                        store.currentID = nil
                    } label: {
                        Label("Groups", systemImage: "arrow.left").frame(minHeight: 44)
                    }
                    Spacer()
                    if store.previousID != nil {
                        Button {
                            store.goBack()
                        } label: {
                            Label("Previous", systemImage: "arrow.uturn.backward").frame(minHeight: 44)
                        }.accessibilityIdentifier("previous-group")
                        Spacer()
                    }
                    Button {
                        store.skip(groupID: group.id)
                    } label: {
                        Text("Skip").tapTarget(width: 44)
                    }
                    .accessibilityIdentifier("skip-group")
                }.font(.subheadline)
                Text("\(group.shots.count) photos").font(.caption).foregroundStyle(Color.muted)
                Text("A MOMENT WORTH KEEPING").font(.caption.weight(.semibold)).tracking(0.8)
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.muted)
                Text(group.title).font(.largeTitle.weight(.medium)).tracking(-1).accessibilityIdentifier("review-title")
                if Features.ai, let ai = group.ai {
                    VStack(alignment: .leading, spacing: 7) {
                        Label("Compared by AI", systemImage: "sparkles").font(.subheadline.weight(.semibold))
                        Text(ai.reason).font(.caption).foregroundStyle(Color.muted)
                        Text(
                            ai.confidence == "low"
                                ? "Similar quality · AI is unsure" : "\(ai.confidence.capitalized) confidence · OpenAI"
                        ).font(.caption2).foregroundStyle(Color.muted)
                    }.padding(16).background(Color.soft, in: RoundedRectangle(cornerRadius: 18))
                }
                if compare {
                    HStack(alignment: .top) {
                        photo(best, label: "Best shot")
                        photo(shot, label: "Preview")
                    }
                } else {
                    ZStack(alignment: .topLeading) {
                        PreviewImage(shot: shot).frame(maxWidth: .infinity).frame(
                            height: 280
                        ).background(Color.soft)
                            .contentShape(Rectangle())
                            .onTapGesture { zooming = true }
                            .accessibilityAddTraits(.isButton).accessibilityHint("Opens the photo full screen")
                            .accessibilityAction { zooming = true }
                            .overlay(alignment: .bottomTrailing) {
                                Button {
                                    zooming = true
                                } label: {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(
                                        .subheadline.weight(.semibold)
                                    )
                                    .frame(width: 44, height: 44).background(.regularMaterial, in: Circle())
                                }.padding(12).accessibilityLabel("Zoom in").accessibilityIdentifier("zoom-open")
                            }
                        if shot.id == group.bestID && group.shots.count > 1 {
                            Label(
                                Features.ai && group.ai != nil || group.isDemo ? "Best shot" : "Suggested",
                                systemImage: "sparkles"
                            )
                            .font(.caption.weight(.semibold)).padding(10).background(
                                .regularMaterial, in: Capsule()
                            ).padding(12)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 22))
                }
                HStack {
                    Button {
                        store.toggle(shot, in: group.id)
                    } label: {
                        if let protection = shot.protection {
                            Label("\(protection) · always kept", systemImage: shot.protectionIcon)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        } else {
                            Label(
                                "Keep this photo",
                                systemImage: group.kept.contains(shot.id) ? "checkmark.circle.fill" : "circle"
                            ).frame(maxWidth: .infinity, minHeight: 48)
                        }
                    }
                    .disabled(shot.protected)
                    .accessibilityValue(group.kept.contains(shot.id) ? "Kept" : "Will be cleared")
                    .background(
                        group.kept.contains(shot.id) ? Color.sage : Color.soft, in: RoundedRectangle(cornerRadius: 14)
                    ).accessibilityIdentifier("keep-photo")
                    Button {
                        if !compare && shot.id == best.id, let other = group.shots.first(where: { $0.id != best.id }) {
                            previewID = other.id
                        }
                        compare.toggle()
                    } label: {
                        Image(systemName: compare ? "photo" : "rectangle.split.2x1").frame(width: 48, height: 48)
                    }.background(Color.soft, in: RoundedRectangle(cornerRadius: 14)).disabled(group.shots.count < 2)
                        .accessibilityLabel("Compare")
                }.font(.caption.weight(.medium))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(group.shots.enumerated()), id: \.element.id) { index, item in
                            Button {
                                previewID = item.id
                                compare = false
                            } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    PreviewImage(shot: item, contentMode: .fill).frame(
                                        width: 72, height: 88
                                    ).clipped()
                                    Image(systemName: group.kept.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(group.kept.contains(item.id) ? Color.ink : .white).padding(5)
                                        .background(.ultraThinMaterial, in: Circle()).padding(3)
                                }
                                .overlay(alignment: .topLeading) {
                                    if item.protected {
                                        Image(systemName: item.protectionIcon).font(.caption2).foregroundStyle(.white)
                                            .padding(5).background(.black.opacity(0.45), in: Circle()).padding(3)
                                    }
                                }.clipShape(RoundedRectangle(cornerRadius: 12)).overlay(
                                    RoundedRectangle(cornerRadius: 12).stroke(
                                        item.id == shot.id ? Color.ink : .clear, lineWidth: 2))
                            }.accessibilityLabel(
                                item.protection.map { "Preview photo \(index + 1), \($0), always kept" }
                                    ?? "Preview photo \(index + 1)"
                            )
                            .accessibilityValue(group.kept.contains(item.id) ? "Kept" : "Will be cleared")
                            .accessibilityHint("Shows this photo above")
                            .accessibilityIdentifier(
                                "preview-\(index + 1)")
                        }
                    }.padding(3)
                }
                Text(shot.label).font(.caption2).foregroundStyle(Color.muted)
                if group.isDemo {
                    Text("Demo pick · No real photos will be deleted.").font(.caption).foregroundStyle(Color.muted)
                } else if Features.ai && group.ai == nil {
                    Text("Local sharpness suggestion. AI has not compared this group yet.").font(.caption)
                        .foregroundStyle(Color.muted)
                }
                Text("You can keep more than one photo.").font(.caption).foregroundStyle(Color.muted)
                if !group.protectedIDs.isEmpty {
                    Text("Favorites and edited photos are always kept.").font(.caption).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("protected-note")
                }
                Button(role: .destructive) {
                    clearingAll = true
                } label: {
                    Label(clearAllTitle, systemImage: "trash").frame(minHeight: 44)
                }.font(.subheadline).disabled(store.deleting).accessibilityIdentifier("clear-all")
            }.padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            // At the largest text sizes only the button stays, so the photos keep most of the screen.
            VStack(spacing: 10) {
                if !textSize.isAccessibilitySize {
                    HStack {
                        Text("Keep \(group.kept.count)")
                        Spacer()
                        Text(
                            group.extras.bytes > 0
                                ? "Clear \(group.extras.count) · \(PhotoSizes.text(group.extras.bytes))"
                                : "Clear \(group.extras.count)"
                        ).foregroundStyle(Color.muted)
                    }.font(.caption)
                }
                Button {
                    store.queue(groupID: group.id, kept: group.kept)
                } label: {
                    Text(
                        group.kept.isEmpty
                            ? "Clear all \(group.shots.count)"
                            : group.kept.count == group.shots.count
                                ? "Keep all photos"
                                : "Keep \(group.kept.count) · Clear \(group.shots.count - group.kept.count)")
                }
                .buttonStyle(PrimaryButton(destructive: group.kept.isEmpty)).disabled(store.deleting)
                .accessibilityIdentifier("finish-group")
                if !textSize.isAccessibilitySize {
                    Text("Nothing is deleted yet. Cleared photos wait on Home, so you can delete them together.")
                        .font(.caption2).fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.muted)
                        .multilineTextAlignment(.center)
                }
            }.padding(.horizontal, 24).padding(.vertical, 14).background(Color.paper)
        }
        .onChange(of: group.bestID) { _, id in previewID = id }
        .fullScreenCover(isPresented: $zooming) {
            GroupZoomView(groupID: group.id, startAt: group.shots.firstIndex { $0.id == shot.id } ?? 0)
                .environmentObject(store)
        }
        .confirmationDialog(
            "\(clearAllTitle)?", isPresented: $clearingAll, titleVisibility: .visible
        ) {
            Button(clearAllTitle, role: .destructive) { store.queue(groupID: group.id, kept: []) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                group.protectedIDs.isEmpty
                    ? "None of these photos will be kept. They wait on Home with the other cleared photos, so you can still put the group back."
                    : "Favorites and edited photos stay. The others wait on Home with the other cleared photos, so you can still put the group back."
            )
        }
    }
    private var clearAllTitle: String {
        let count = group.clearable.count
        if group.protectedIDs.isEmpty { return "Clear all \(count) photos" }
        return count == 1 ? "Clear the 1 unprotected photo" : "Clear all \(count) unprotected photos"
    }
    private func photo(_ shot: Shot, label: String) -> some View {
        VStack {
            PreviewImage(shot: shot).frame(height: 240)
            Text(label).font(.caption)
        }.frame(maxWidth: .infinity)
    }
}
