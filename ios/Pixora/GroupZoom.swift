import Photos
import SwiftUI

/// A group's photos full screen, sharp enough to judge eyes and focus. The zoom and position
/// stay the same when switching photos, so the same spot can be compared photo by photo.
struct GroupZoomView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let groupID: String
    /// Compare's marks, so a photo kept here is kept there too, before the group is saved.
    let isKept: (Shot) -> Bool
    let toggle: (Shot) -> Void
    /// Told which photo is shown, so Compare opens on it when Zoom closes.
    let onShow: (String) -> Void
    @State private var index: Int
    /// Only the shown photo and its neighbours: a burst of 60 full-size images would hold
    /// hundreds of megabytes.
    @State private var images: [String: UIImage] = [:]
    /// Photos Photos could not give, for example in iCloud while offline. They offer Try again.
    @State private var failed: Set<String> = []
    @State private var retries = 0
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        groupID: String, startAt index: Int, isKept: @escaping (Shot) -> Bool, toggle: @escaping (Shot) -> Void,
        onShow: @escaping (String) -> Void = { _ in }
    ) {
        self.isKept = isKept
        self.toggle = toggle
        self.onShow = onShow
        self.groupID = groupID
        _index = State(initialValue: index)
    }

    private var group: PhotoGroup? { store.groups.first { $0.id == groupID } }

    var body: some View {
        NavigationStack {
            if let group, !group.suggestedFirst.isEmpty {
                let shot = group.suggestedFirst[min(index, group.suggestedFirst.count - 1)]
                content(group, shot)
            } else {
                Color.studioDark.ignoresSafeArea().onAppear { dismiss() }
            }
        }
    }

    private func content(_ group: PhotoGroup, _ shot: Shot) -> some View {
        VStack(spacing: 0) {
            AdaptiveStack(spacing: 8) {
                Button(scale > 1 ? "Fit" : "Zoom in") {
                    withAnimation(motion) { toggleZoom() }
                }
                .buttonStyle(StudioPillButton(onDark: true))
                .accessibilityIdentifier("studio-zoom-toggle")
                Text("\(index + 1) of \(group.suggestedFirst.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.studioMuted)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("studio-zoom-position")
                Button("Done") { dismiss() }
                    .buttonStyle(StudioPillButton(onDark: true))
                    .accessibilityIdentifier("zoom-done")
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            ZStack {
                Color.studioDark
                if let image = images[shot.id] {
                    Image(uiImage: image).resizable().scaledToFit().scaleEffect(scale).offset(offset)
                        .accessibilityLabel("\(shot.label), photo \(index + 1) of \(group.suggestedFirst.count)")
                        .accessibilityAction(named: "Next photo") { show(index + 1, in: group) }
                        .accessibilityAction(named: "Previous photo") { show(index - 1, in: group) }
                        .accessibilityIdentifier("zoom-photo")
                } else if failed.contains(shot.id) {
                    VStack(spacing: 12) {
                        Text("This photo could not be loaded. If it is in iCloud, check your connection.")
                            .font(.subheadline).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again") {
                            failed.remove(shot.id)
                            retries += 1
                        }
                        .buttonStyle(StudioPillButton(onDark: true))
                        .accessibilityIdentifier("zoom-retry")
                    }
                    .padding(24)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("zoom-failed")
                } else {
                    ProgressView().tint(.white)
                        .accessibilityLabel("Loading photo")
                }
                if group.suggestedFirst.count > 1 {
                    HStack {
                        arrow("chevron.left", label: "Previous photo") { show(index - 1, in: group) }
                            .opacity(index > 0 ? 1 : 0)
                        Spacer()
                        arrow("chevron.right", label: "Next photo") { show(index + 1, in: group) }
                            .opacity(index < group.suggestedFirst.count - 1 ? 1 : 0)
                    }.padding(.horizontal, 8)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(gestures(group))
            .onTapGesture(count: 2) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    toggleZoom()
                }
            }
            controls(group, shot)
        }
        .foregroundStyle(Color.paper)
        .background(Color.studioDark.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(shot.id)/\(retries)") { await load(around: index, in: group) }
        .onChange(of: shot.id, initial: true) { _, id in onShow(id) }
    }

    private var motion: Animation? { reduceMotion ? nil : .default }

    private func controls(_ group: PhotoGroup, _ shot: Shot) -> some View {
        VStack(spacing: 12) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(group.suggestedFirst.enumerated()), id: \.element.id) { position, item in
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
                                        if isKept(item) {
                                            Image(systemName: "checkmark").studioBadge(onDark: true)
                                        }
                                    }
                                    .opacity(isKept(item) ? 1 : 0.55)
                            }
                            .id(position)
                            .accessibilityLabel(
                                "Photo \(position + 1)\(isKept(item) ? ", kept" : ", to clear")")
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 2)
                }
                .onChange(of: index) { _, value in withAnimation(motion) { reader.scrollTo(value, anchor: .center) } }
            }
            Button {
                toggle(shot)
            } label: {
                Group {
                    if let protection = shot.protection {
                        Label("\(protection) · always kept", systemImage: shot.protectionIcon)
                    } else {
                        Label(
                            isKept(shot) ? "Kept" : "Keep this photo",
                            systemImage: isKept(shot) ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
            .buttonStyle(PrimaryButton(onDark: true))
            .disabled(shot.protected || group.reviewed || store.deleting)
            .padding(.horizontal, 16)
            .accessibilityValue(isKept(shot) ? "Kept" : "Will be cleared")
            .accessibilityIdentifier("zoom-keep")
            if !textSize.isAccessibilitySize {
                Text("Pinch or double-tap to zoom. The zoom stays when you switch photos.")
                    .font(.caption).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 12)
        .background(Color.studioDark)
    }

    private func arrow(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.title3).foregroundStyle(.white)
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
        guard group.suggestedFirst.indices.contains(position) else { return }
        index = position
    }

    private func resetZoom() {
        scale = 1
        baseScale = 1
        offset = .zero
        baseOffset = .zero
    }

    private func toggleZoom() {
        if scale > 1 {
            resetZoom()
        } else {
            scale = 3
            baseScale = 3
        }
    }

    /// Loads the shown photo first, then its neighbours, so switching is instant. Photos
    /// further away are let go, so memory stays the same however long the group is.
    private func load(around position: Int, in group: PhotoGroup) async {
        let window = Self.window(around: position, count: group.suggestedFirst.count)
        let keep = Set(window.map { group.suggestedFirst[$0].id })
        images = images.filter { keep.contains($0.key) }
        for index in window {
            let shot = group.suggestedFirst[index]
            guard images[shot.id] == nil, !failed.contains(shot.id) else { continue }
            if let image = await image(for: shot) {
                images[shot.id] = image
            } else if !Task.isCancelled {
                failed.insert(shot.id)
            }
        }
    }

    /// The shown photo first, then the next and the previous one.
    static func window(around position: Int, count: Int) -> [Int] {
        [position, position + 1, position - 1].filter { (0..<count).contains($0) }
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
