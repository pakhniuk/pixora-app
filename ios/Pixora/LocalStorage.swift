import Photos
import SwiftUI

/// Writes the saved library on a background queue. Rapid saves are coalesced so only
/// the newest state is encoded, and writes always happen in the order they were asked for.
final class LibraryWriter: @unchecked Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "pixora.library-writer", qos: .userInitiated)
    private let lock = NSLock()
    private var latest: SavedLibrary?

    init(url: URL) {
        self.url = url
    }

    /// Fire-and-forget save for choices that can be made again.
    func enqueue(_ library: SavedLibrary, onFailure: @escaping @Sendable () -> Void) {
        lock.withLock { latest = library }
        queue.async { [self] in
            let next = lock.withLock {
                let value = latest
                latest = nil
                return value
            }
            guard let next else { return }
            do { try write(next) } catch { onFailure() }
        }
    }

    /// Returns only after the state is on disk. The deletion journal depends on this.
    func writeNow(_ library: SavedLibrary) async throws {
        lock.withLock { latest = nil }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                continuation.resume(with: Result { try write(library) })
            }
        }
    }

    private func write(_ library: SavedLibrary) throws {
        try JSONEncoder().encode(library).write(
            to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Reads, writes and decodes cached previews. Its async methods run off the main actor.
final class PreviewStore: @unchecked Sendable {
    private let directory: URL
    private let decoded = NSCache<NSString, UIImage>()

    init(directory: URL) {
        self.directory = directory
        decoded.totalCostLimit = 150 * 1024 * 1024
    }

    /// Includes the edit date because an edited photo keeps its ID but has a new preview.
    func cacheKey(for shot: Shot) -> String {
        "\(shot.id)|\(shot.modified?.timeIntervalSince1970 ?? 0)"
    }

    func data(for shot: Shot) throws -> Data {
        if let name = shot.demoImage, let url = Bundle.main.url(forResource: name, withExtension: "jpg") {
            return try Data(contentsOf: url)
        }
        return try Data(contentsOf: directory.appendingPathComponent(shot.id + ".jpg"))
    }

    func cachedImage(for shot: Shot) -> UIImage? {
        decoded.object(forKey: cacheKey(for: shot) as NSString)
    }

    /// Nil when the preview cannot be read; views then show `MissingPhoto`.
    func image(for shot: Shot) async -> UIImage? {
        if let cached = cachedImage(for: shot) { return cached }
        var bytes = try? data(for: shot)
        if bytes == nil { bytes = await refetch(shot) }
        guard let bytes, let image = UIImage(data: bytes) else { return nil }
        let prepared = image.preparingForDisplay() ?? image
        let cost = Int(prepared.size.width * prepared.size.height * prepared.scale * prepared.scale) * 4
        decoded.setObject(prepared, forKey: cacheKey(for: shot) as NSString, cost: cost)
        return prepared
    }

    func cachedThumbnail(for shot: Shot) -> UIImage? {
        decoded.object(forKey: ("thumb|" + cacheKey(for: shot)) as NSString) ?? cachedImage(for: shot)
    }

    /// A small preview straight from Photos, cached in memory only. Demo photos and photos
    /// Photos cannot find fall back to the large preview.
    func thumbnail(for shot: Shot) async -> UIImage? {
        if let cached = cachedThumbnail(for: shot) { return cached }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited, shot.demoImage == nil,
            let identifier = shot.assetIdentifier,
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject,
            let image = try? await PhotoLibrary.preview(asset, side: 300)
        else { return await self.image(for: shot) }
        let prepared = image.preparingForDisplay() ?? image
        let cost = Int(prepared.size.width * prepared.size.height * prepared.scale * prepared.scale) * 4
        decoded.setObject(prepared, forKey: ("thumb|" + cacheKey(for: shot)) as NSString, cost: cost)
        return prepared
    }

    /// Reads a preview from Photos again when its cached copy was removed, for example
    /// when a looser similarity level brings a lone photo into a group.
    private func refetch(_ shot: Shot) async -> Data? {
        // Never prompt for access just to show a thumbnail; only a scan asks.
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited, shot.demoImage == nil,
            let identifier = shot.assetIdentifier,
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject,
            asset.modificationDate == shot.modified,
            let image = try? await PhotoLibrary.preview(asset), let jpeg = image.jpegData(compressionQuality: 0.85)
        else { return nil }
        try? jpeg.write(
            to: directory.appendingPathComponent(shot.id + ".jpg"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return jpeg
    }

    func remove(id: String) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(id + ".jpg"))
    }

    /// Removes previews that no remaining group shows, such as lone photos after a scan.
    func removeOrphans(keeping referenced: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "jpg" {
            if !referenced.contains(file.deletingPathExtension().lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}

/// Shows a cached preview, decoding it off the main actor. It shows a placeholder rather
/// than the previous photo while loading, so a label can never sit under the wrong image.
struct PreviewImage: View {
    @EnvironmentObject private var store: LibraryStore
    let shot: Shot
    var contentMode: ContentMode = .fit
    @State private var loaded: (key: String, image: UIImage?)?

    var body: some View {
        let key = store.previews.cacheKey(for: shot)
        let image = store.previews.cachedImage(for: shot) ?? (loaded?.key == key ? loaded?.image : nil)
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else if loaded?.key == key {
                MissingPhoto()
            } else {
                Color.soft
            }
        }
        .accessibilityElement()
        .accessibilityLabel(shot.protection.map { "\(shot.label), \($0)" } ?? shot.label)
        .accessibilityAddTraits(.isImage)
        .task(id: key) {
            let result = await Timing.measure("Preview image") { await store.previews.image(for: shot) }
            loaded = (key, result)
        }
    }
}

/// A photo whose preview cannot be read: a quiet tile with a sharp outline icon drawn at the
/// tile's own size, never a small system image stretched until it blurs.
struct MissingPhoto: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Image(systemName: "photo")
                .font(.system(size: min(max(side * 0.24, 12), 48), weight: .light))
                .foregroundStyle(Color.muted.opacity(0.8))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.soft)
        .accessibilityHidden(true)
    }
}
