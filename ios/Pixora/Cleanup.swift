import SwiftUI

/// Home's clean-up sections: screenshots, large videos, and blurry or dark photos. Each opens
/// a grid where the person picks what to clear and what to keep.
struct CleanupSection: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var open: CleanupKind?

    var body: some View {
        let rows = CleanupKind.allCases.map { ($0, store.candidates($0)) }
            .filter { !$0.1.isEmpty || store.keptCount($0.0) > 0 }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Clean up").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(rows, id: \.0) { kind, shots in
                    Button {
                        open = kind
                    } label: {
                        AdaptiveStack(spacing: 14) {
                            Image(systemName: kind.icon).font(.headline).frame(width: 44, height: 44)
                                .background(Color.sage, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title).font(.subheadline.weight(.semibold))
                                Text(Self.detail(kind, shots)).font(.caption).foregroundStyle(Color.muted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                .foregroundStyle(Color.muted).accessibilityHidden(true)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.soft, in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(store.deleting)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("cleanup-open-\(kind.rawValue)")
                }
            }
            .sheet(item: $open) { CleanupView(kind: $0).environmentObject(store) }
        }
    }

    static func detail(_ kind: CleanupKind, _ shots: [Shot]) -> String {
        guard !shots.isEmpty else { return "All sorted" }
        let noun =
            switch kind {
            case .screenshots: shots.count == 1 ? "screenshot" : "screenshots"
            case .videos: shots.count == 1 ? "video" : "videos"
            case .lowQuality: shots.count == 1 ? "photo" : "photos"
            }
        let bytes = shots.bytes
        return bytes > 0 ? "\(shots.count) \(noun) · \(PhotoSizes.text(bytes))" : "\(shots.count) \(noun)"
    }
}

/// One clean-up section as a grid. Tapping a photo selects it; touching and holding shows it
/// larger. Clear moves the selection to Ready to clear on Home; Keep hides it from the section.
struct CleanupView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let kind: CleanupKind
    @State private var selected: Set<String> = []
    @State private var started = false
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 4)]

    var body: some View {
        let shots = store.candidates(kind)
        let chosen = shots.filter { selected.contains($0.id) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(kind.explanation).font(.subheadline).foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if shots.isEmpty {
                        Text(emptyText).font(.title3.weight(.medium)).padding(.vertical, 24)
                            .accessibilityIdentifier("cleanup-empty")
                    } else {
                        Text("Touch and hold a \(kind == .videos ? "video" : "photo") to see it larger.")
                            .font(.caption).foregroundStyle(Color.muted)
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
                if !shots.isEmpty { actions(chosen) }
            }
            .navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.accessibilityIdentifier("cleanup-close")
                }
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
        .onAppear {
            guard !started else { return }
            started = true
            if kind.selectsAll { selected = Set(shots.map(\.id)) }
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
                    .buttonStyle(PrimaryButton(destructive: true)).accessibilityIdentifier("cleanup-clear")
                }
                .disabled(store.deleting)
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
        return Button {
            if isSelected { selected.remove(shot.id) } else { selected.insert(shot.id) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Color.soft.aspectRatio(1, contentMode: .fit)
                    .overlay { ThumbnailImage(shot: shot) }
                    .clipped()
                    .overlay { if isSelected { Color.black.opacity(0.25) } }
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(isSelected ? Color.danger : .white)
                            .background(isSelected ? Color.white : Color.black.opacity(0.55), in: Circle())
                            .padding(5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                // Under the video rather than on it, so it can grow with the text size.
                if let badge = Self.badge(shot) {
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
        } preview: {
            PreviewImage(shot: shot).frame(width: 340, height: 440).background(Color.soft)
        }
        // One element per cell: its label already says what the badge shows.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(shot, kind: kind))
        .accessibilityValue(isSelected ? "Selected to clear" : "Not selected")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if isSelected { selected.remove(shot.id) } else { selected.insert(shot.id) } }
        .accessibilityIdentifier("cleanup-\(shot.id)")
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
            return date.map { "Photo, \($0)" } ?? "Photo"
        }
    }
}

/// A small preview read from Photos for grids of many photos. Kept in memory only, so a
/// section with thousands of screenshots fills no storage.
struct ThumbnailImage: View {
    @EnvironmentObject private var store: LibraryStore
    let shot: Shot
    @State private var loaded: (key: String, image: UIImage)?

    var body: some View {
        let key = store.previews.cacheKey(for: shot)
        let image = store.previews.cachedThumbnail(for: shot) ?? (loaded?.key == key ? loaded?.image : nil)
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.soft
            }
        }
        .accessibilityHidden(true)
        .task(id: key) {
            let result = await store.previews.thumbnail(for: shot)
            loaded = (key, result)
        }
    }
}
