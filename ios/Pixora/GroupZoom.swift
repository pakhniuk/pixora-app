import Photos
import SwiftUI

/// A group's photos full screen, sharp enough to judge eyes and focus. The zoom and position
/// stay the same when switching photos, so the same spot can be compared photo by photo.
struct GroupZoomView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let groupID: String
    @State private var index: Int
    @State private var images: [String: UIImage] = [:]
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @Environment(\.dynamicTypeSize) private var textSize

    init(groupID: String, startAt index: Int) {
        self.groupID = groupID
        _index = State(initialValue: index)
    }

    private var group: PhotoGroup? { store.groups.first { $0.id == groupID } }

    var body: some View {
        NavigationStack {
            if let group, !group.shots.isEmpty {
                let shot = group.shots[min(index, group.shots.count - 1)]
                content(group, shot)
            } else {
                Color.black.ignoresSafeArea().onAppear { dismiss() }
            }
        }
    }

    private func content(_ group: PhotoGroup, _ shot: Shot) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if let image = images[shot.id] {
                    Image(uiImage: image).resizable().scaledToFit().scaleEffect(scale).offset(offset)
                        .accessibilityLabel("\(shot.label), photo \(index + 1) of \(group.shots.count)")
                        .accessibilityIdentifier("zoom-photo")
                } else {
                    ProgressView().tint(.white)
                }
                if group.shots.count > 1 {
                    HStack {
                        arrow("chevron.left", label: "Previous photo") { show(index - 1, in: group) }
                            .opacity(index > 0 ? 1 : 0)
                        Spacer()
                        arrow("chevron.right", label: "Next photo") { show(index + 1, in: group) }
                            .opacity(index < group.shots.count - 1 ? 1 : 0)
                    }.padding(.horizontal, 8)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(gestures(group))
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if scale > 1 {
                        resetZoom()
                    } else {
                        scale = 3
                        baseScale = 3
                    }
                }
            }
            controls(group, shot)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("\(index + 1) of \(group.shots.count)").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                // The app's ink colour reads as greyed out on black, so the bar's buttons are white.
                Button {
                    dismiss()
                } label: {
                    Text("Done").fontWeight(.semibold).foregroundStyle(.white)
                }.accessibilityIdentifier("zoom-done")
            }
            if scale > 1 {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        withAnimation { resetZoom() }
                    } label: {
                        Text("Fit").foregroundStyle(.white)
                    }
                }
            }
        }
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .tint(.white)
        .task(id: shot.id) { await load(around: index, in: group) }
    }

    private func controls(_ group: PhotoGroup, _ shot: Shot) -> some View {
        VStack(spacing: 12) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(group.shots.enumerated()), id: \.element.id) { position, item in
                            Button {
                                show(position, in: group)
                            } label: {
                                PreviewImage(shot: item, contentMode: .fill).frame(width: 52, height: 64).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9).stroke(
                                            position == index ? Color.white : .clear, lineWidth: 2)
                                    )
                                    .overlay(alignment: .bottomTrailing) {
                                        if group.kept.contains(item.id) {
                                            Image(systemName: "checkmark.circle.fill").font(.caption)
                                                .foregroundStyle(Color.ink).background(.white, in: Circle()).padding(3)
                                        }
                                    }
                                    .opacity(group.kept.contains(item.id) ? 1 : 0.55)
                            }
                            .id(position)
                            .accessibilityLabel(
                                "Photo \(position + 1)\(group.kept.contains(item.id) ? ", kept" : ", to clear")")
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 2)
                }
                .onChange(of: index) { _, value in withAnimation { reader.scrollTo(value, anchor: .center) } }
            }
            Button {
                store.toggle(shot, in: group.id)
            } label: {
                Group {
                    if let protection = shot.protection {
                        Label("\(protection) · always kept", systemImage: shot.protectionIcon)
                    } else {
                        Label(
                            group.kept.contains(shot.id) ? "Kept" : "Keep this photo",
                            systemImage: group.kept.contains(shot.id) ? "checkmark.circle.fill" : "circle")
                    }
                }
                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(group.kept.contains(shot.id) ? Color.ink : .white)
                .background(
                    group.kept.contains(shot.id) ? Color.sage : Color.white.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(shot.protected || group.reviewed || store.deleting)
            .padding(.horizontal, 16)
            .accessibilityValue(group.kept.contains(shot.id) ? "Kept" : "Will be cleared")
            .accessibilityIdentifier("zoom-keep")
            if !textSize.isAccessibilitySize {
                Text("Pinch or double-tap to zoom. The zoom stays when you switch photos.")
                    .font(.caption).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 12)
        .background(Color.black)
    }

    private func arrow(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.title3.weight(.semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(.black.opacity(0.35), in: Circle())
        }.accessibilityLabel(label)
    }

    private func gestures(_ group: PhotoGroup) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in scale = min(8, max(1, baseScale * value.magnification)) }
            .onEnded { _ in
                baseScale = scale
                if scale == 1 { resetZoom() }
            }
            .simultaneously(
                with: DragGesture()
                    .onChanged { value in
                        guard scale > 1 else { return }
                        offset = CGSize(
                            width: baseOffset.width + value.translation.width,
                            height: baseOffset.height + value.translation.height)
                    }
                    .onEnded { value in
                        if scale > 1 {
                            baseOffset = offset
                        } else if abs(value.translation.width) > 60,
                            abs(value.translation.width) > abs(value.translation.height)
                        {
                            // Without zoom, a swipe moves to the next or previous photo.
                            show(index + (value.translation.width < 0 ? 1 : -1), in: group)
                        }
                    })
    }

    private func show(_ position: Int, in group: PhotoGroup) {
        guard group.shots.indices.contains(position) else { return }
        index = position
    }

    private func resetZoom() {
        scale = 1
        baseScale = 1
        offset = .zero
        baseOffset = .zero
    }

    /// Loads the shown photo first, then its neighbours, so switching is instant.
    private func load(around position: Int, in group: PhotoGroup) async {
        for offset in [0, 1, -1] {
            let index = position + offset
            guard group.shots.indices.contains(index) else { continue }
            let shot = group.shots[index]
            if images[shot.id] == nil, let image = await image(for: shot) { images[shot.id] = image }
        }
    }

    /// A 2,048-pixel image from Photos, or the bundled image for demo photos.
    private func image(for shot: Shot) async -> UIImage? {
        guard let identifier = shot.assetIdentifier else { return await store.previews.image(for: shot) }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            return nil
        }
        return try? await PhotoLibrary.preview(asset, side: 2048)
    }
}
