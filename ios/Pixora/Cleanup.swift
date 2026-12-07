import AVKit
import SwiftUI

/// One clean-up section as a grid, pushed from Home's Library card, so the system back button
/// and the swipe from the edge return to it. Tapping a photo selects it; the button in its corner
/// shows it larger without changing the selection. Nothing starts selected. Clear moves the
/// selection to Ready to clear; Keep hides it from the section.
struct CleanupView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dynamicTypeSize) private var textSize
    let kind: CleanupKind
    @State private var selected: Set<String> = []
    @State private var preview: CleanupPreviewRequest?
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 4)]

    var body: some View {
        let shots = store.candidates(kind)
        let chosen = shots.filter { selected.contains($0.id) }
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    StudioHeading(kind.title, size: 34)
                    Text(kind.explanation).font(.subheadline).foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if shots.isEmpty {
                        StudioState(symbol: "checkmark", title: emptyText, titleID: "cleanup-empty")
                    } else {
                        // Words only: VoiceOver read an inline symbol as "Enter Full Screen".
                        Text(
                            "Tap \(kind == .videos ? "a video" : "a photo") to select it, or the button in its corner to see it larger."
                        )
                        .font(.caption).foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(shots) { cell($0) }
                        }
                    }
                    let kept = store.keptCount(kind)
                    if kept > 0 {
                        Button {
                            store.showKeptAgain(kind)
                        } label: {
                            Text("Show the \(kept) kept \(kept == 1 ? "one" : "ones") again").tapTarget()
                        }.font(.subheadline).accessibilityIdentifier("cleanup-show-kept")
                    }
                }.padding(16)
            }
            .background(Color.paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                // With nothing selected at the largest sizes the bar would only repeat the note
                // above the grid, while hiding a quarter of the screen.
                if !shots.isEmpty && !(chosen.isEmpty && textSize.isAccessibilitySize) { actions(chosen) }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.paper, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if !shots.isEmpty {
                        let all = chosen.count == shots.count
                        Button(all ? "Deselect all" : "Select all") {
                            selected = all ? [] : Set(shots.map(\.id))
                        }.accessibilityIdentifier("cleanup-select-all")
                    }
                }
            }
            .tint(Color.ink)
        }
        .foregroundStyle(Color.ink)
        .fullScreenCover(item: $preview) { request in
            StudioCleanupPreview(
                shots: request.shots,
                index: request.index,
                kind: kind,
                isSelected: { selected.contains($0.id) },
                onToggle: { toggleSelection($0.id) },
                onKeep: {
                    store.keep([$0.id])
                    selected.remove($0.id)
                }
            )
        }
    }

    private var emptyText: String {
        switch kind {
        case .screenshots: "No screenshots left to sort."
        case .videos: "No videos left to sort."
        case .lowQuality: "No very blurry or dark photos left."
        }
    }

    private func actions(_ chosen: [Shot]) -> some View {
        let ids = Set(chosen.map(\.id))
        let bytes = chosen.bytes
        return VStack(spacing: 10) {
            if chosen.isEmpty {
                Text("Tap the \(kind == .videos ? "videos" : "photos") you want to clear or keep.")
                    .font(.subheadline).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 50)
                    .accessibilityIdentifier("cleanup-hint")
            } else {
                Button {
                    preview = CleanupPreviewRequest(shots: chosen, index: 0)
                } label: {
                    Label(
                        chosen.count == 1 ? "Preview selected" : "Preview \(chosen.count) selected",
                        systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(StudioPillButton())
                .accessibilityIdentifier("cleanup-preview-selected")
                AdaptiveStack(spacing: 10) {
                    Button {
                        store.keep(ids)
                        selected.subtract(ids)
                    } label: {
                        Text("Keep \(chosen.count)").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color.soft, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("cleanup-keep")
                    .accessibilityHint("They stay in Photos and stop showing here")
                    Button {
                        store.clear(ids, in: kind)
                        selected.subtract(ids)
                    } label: {
                        Text(bytes > 0 ? "Clear \(chosen.count) · \(PhotoSizes.text(bytes))" : "Clear \(chosen.count)")
                    }
                    // Clear only moves photos to Ready to clear; red is kept for the final Delete.
                    .buttonStyle(PrimaryButton()).accessibilityIdentifier("cleanup-clear")
                    // The note under the buttons is hidden at the largest sizes; VoiceOver always says it.
                    .accessibilityHint("Moves them to Ready to clear. Nothing is deleted yet.")
                }
                .disabled(store.reviewLocked)
            }
            if !textSize.isAccessibilitySize {
                Text("Nothing is deleted yet. Cleared items wait on Home, so you can delete them together.")
                    .font(.caption2).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).background(Color.paper)
    }

    private func cell(_ shot: Shot) -> some View {
        let isSelected = selected.contains(shot.id)
        let shots = store.candidates(kind)
        return Button {
            if isSelected { selected.remove(shot.id) } else { selected.insert(shot.id) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Color.soft.aspectRatio(1, contentMode: .fit)
                    .overlay { ThumbnailImage(shot: shot) }
                    .clipped()
                    .overlay { if isSelected { Color.black.opacity(0.25) } }
                    .overlay(alignment: .topTrailing) {
                        // Capped: on a small tile a larger mark would cover the photo and the
                        // preview button. The cell's label and value carry the state in words.
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .foregroundStyle(isSelected ? Color.ink : .white)
                            .background(isSelected ? Color.white : Color.black.opacity(0.55), in: Circle())
                            .padding(5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                // Under the video rather than on it, so it can grow with the text size.
                if let badge = Self.badge(shot) ?? LowQuality.reason(shot) {
                    Text(badge).font(.caption).foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(isSelected ? "Don't clear" : "Select to clear", systemImage: isSelected ? "circle" : "trash") {
                if isSelected { selected.remove(shot.id) } else { selected.insert(shot.id) }
            }
            Button("Keep", systemImage: "checkmark") {
                store.keep([shot.id])
                selected.remove(shot.id)
            }
            Button("Open preview", systemImage: "arrow.up.left.and.arrow.down.right") {
                preview = CleanupPreviewRequest(shots: shots, index: shots.firstIndex { $0.id == shot.id } ?? 0)
            }
        } preview: {
            PreviewImage(shot: shot).frame(width: 340, height: 440).background(Color.soft)
        }
        // One element per cell: its label already says what the badge shows.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(shot, kind: kind))
        .accessibilityValue(isSelected ? "Selected to clear" : "Not selected")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if isSelected { selected.remove(shot.id) } else { selected.insert(shot.id) } }
        .accessibilityAction(named: "Open preview") {
            preview = CleanupPreviewRequest(shots: shots, index: shots.firstIndex { $0.id == shot.id } ?? 0)
        }
        .accessibilityIdentifier("cleanup-\(shot.id)")
        // Outside the cell's single accessibility element, so VoiceOver reaches it on its own.
        .overlay(alignment: .topLeading) {
            // A visible way to look closer that leaves the selection as it is.
            Button {
                preview = CleanupPreviewRequest(shots: shots, index: shots.firstIndex { $0.id == shot.id } ?? 0)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.black.opacity(0.55), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show larger")
            .accessibilityIdentifier("cleanup-open-\(shot.id)")
        }
    }

    private func toggleSelection(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    /// Length and size on videos, so the largest are easy to spot.
    static func badge(_ shot: Shot) -> String? {
        guard let duration = shot.duration else { return nil }
        let time = Duration.seconds(duration.rounded()).formatted(
            .time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
        return shot.bytes.map { "\(time) · \(PhotoSizes.text($0))" } ?? time
    }

    static func label(_ shot: Shot, kind: CleanupKind) -> String {
        let date = shot.created.map { $0.formatted(date: .abbreviated, time: .omitted) }
        switch kind {
        case .screenshots:
            return date.map { "Screenshot, \($0)" } ?? "Screenshot"
        case .videos:
            let length = shot.duration.map {
                Duration.seconds($0.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
            }
            return (["Video", length, shot.bytes.map(PhotoSizes.text), date].compactMap { $0 }).joined(separator: ", ")
        case .lowQuality:
            return ([LowQuality.reason(shot).map { "Photo, \($0.lowercased())" } ?? "Photo", date].compactMap { $0 })
                .joined(separator: ", ")
        }
    }
}

/// Which items the preview walks through: every selected one, or the whole section from the
/// item whose corner button was tapped.
struct CleanupPreviewRequest: Identifiable {
    let id = UUID()
    let shots: [Shot]
    let index: Int

    /// "2 of 5" under the title, or nothing for one item.
    static func position(_ index: Int, of count: Int) -> String? {
        count > 1 ? "\((index + 1).formatted()) of \(count.formatted())" : nil
    }
}

private struct StudioCleanupPreview: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    let shots: [Shot]
    @State var index: Int
    let kind: CleanupKind
    let isSelected: (Shot) -> Bool
    let onToggle: (Shot) -> Void
    let onKeep: (Shot) -> Void
    /// Items kept here leave the section, so the preview skips them.
    @State private var keptHere: Set<String> = []

    private var items: [Shot] { shots.filter { !keptHere.contains($0.id) } }

    var body: some View {
        let items = items
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(CleanupPreviewRequest.position(index, of: items.count) ?? "Preview")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .accessibilityIdentifier("cleanup-preview-position")
                        Spacer()
                        Button("Done") { dismiss() }
                            .buttonStyle(StudioPillButton(onDark: true))
                            .accessibilityIdentifier("cleanup-preview-close")
                    }
                    if items.indices.contains(index) {
                        let shot = items[index]
                        page(shot, count: items.count)
                    }
                }
                .padding(20)
            }
        }
        .foregroundStyle(Color.paper)
        .background(Color.studioDark.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: items.count) { _, count in
            if count == 0 { dismiss() } else { index = min(index, count - 1) }
        }
    }

    @ViewBuilder private func page(_ shot: Shot, count: Int) -> some View {
        let selected = isSelected(shot)
        StudioHeading(CleanupView.label(shot, kind: kind), size: 32)
            .accessibilityIdentifier("cleanup-preview-title")
        if shot.isVideo {
            CleanupVideo(shot: shot).id(shot.id)
        } else {
            StudioCover(height: 310) { PreviewImage(shot: shot) }.id(shot.id)
                .accessibilityHidden(true)
        }
        Text(selected ? "Selected to clear" : "Not selected")
            .font(.subheadline).foregroundStyle(Color.studioMuted)
            .accessibilityIdentifier("cleanup-preview-state")
        AdaptiveStack(spacing: 8) {
            // Changing the selection stays here, so the person can go on to the next item.
            Button(selected ? "Don’t clear" : "Select to clear") { onToggle(shot) }
                .buttonStyle(StudioPillButton(onDark: true))
                .accessibilityIdentifier("cleanup-preview-toggle")
            Button("Keep") {
                onKeep(shot)
                keptHere.insert(shot.id)
            }
            .buttonStyle(StudioPillButton(onDark: true))
            .accessibilityIdentifier("cleanup-preview-keep")
        }
        .disabled(store.deleting)
        if count > 1 {
            // Stacked at the largest text sizes, where side by side broke the words.
            AdaptiveStack(spacing: 8) {
                Button("Previous", systemImage: "chevron.left") { index = max(index - 1, 0) }
                    .disabled(index == 0)
                    .accessibilityIdentifier("cleanup-preview-previous")
                if !textSize.isAccessibilitySize { Spacer() }
                Button("Next", systemImage: "chevron.right") { index = min(index + 1, count - 1) }
                    .disabled(index >= count - 1)
                    .accessibilityIdentifier("cleanup-preview-next")
            }
            .buttonStyle(StudioPillButton(onDark: true))
        }
    }
}

/// A video from Photos that plays in place. It may have to come from iCloud first, so it says
/// so while loading and offers Try again if that fails. The demo and test items have no video
/// and show their still.
/// A video played in place, downloaded from iCloud if needed, with a retry if that fails.
struct CleanupVideo: View {
    let shot: Shot
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        StudioCover(height: 310) {
            if let player {
                VideoPlayer(player: player)
                    .accessibilityIdentifier("cleanup-video-player")
            } else if failed {
                VStack(spacing: 10) {
                    Text("The video could not be loaded. If it is in iCloud, check your connection.")
                        .font(.subheadline).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Try again") {
                        failed = false
                        attempt += 1
                    }
                    .buttonStyle(StudioPillButton(onDark: true))
                    .accessibilityIdentifier("cleanup-video-retry")
                }
                .padding(20)
            } else if shot.assetIdentifier == nil {
                PreviewImage(shot: shot).accessibilityHidden(true)
            } else {
                ZStack {
                    PreviewImage(shot: shot).opacity(0.4).accessibilityHidden(true)
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading video…").font(.subheadline)
                    }
                }
            }
        }
        .task(id: attempt) {
            guard let identifier = shot.assetIdentifier else { return }
            do {
                let item = try await PhotoLibrary.playerItem(identifier)
                player = AVPlayer(playerItem: item)
            } catch {
                failed = true
            }
        }
        .onDisappear { player?.pause() }
    }
}

/// A small preview read from Photos for grids of many photos. Kept in memory only, so a
/// section with thousands of screenshots fills no storage.
struct ThumbnailImage: View {
    @EnvironmentObject private var store: LibraryStore
    let shot: Shot
    @State private var loaded: (key: String, image: UIImage?)?

    var body: some View {
        let key = store.previews.cacheKey(for: shot)
        let image = store.previews.cachedThumbnail(for: shot) ?? (loaded?.key == key ? loaded?.image : nil)
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if loaded?.key == key {
                MissingPhoto()
            } else {
                Color.soft
            }
        }
        .accessibilityHidden(true)
        .task(id: key) {
            let result = await Timing.measure("Thumbnail") { await store.previews.thumbnail(for: shot) }
            loaded = (key, result)
        }
    }
}
