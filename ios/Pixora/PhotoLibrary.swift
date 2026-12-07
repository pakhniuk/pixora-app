import AVFoundation
import Photos
import UIKit

/// Bridges a callback request to async code and resumes exactly once. Task
/// cancellation or the timeout ends the wait at once and cancels the underlying
/// work, even when that work never calls back.
final class CancellableRequest<Value: Sendable>: @unchecked Sendable {
    typealias Completion = @Sendable (Result<Value, Error>) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var result: Result<Value, Error>?
    private var cancelWork: (@Sendable () -> Void)?
    private var timer: DispatchWorkItem?

    static func run(
        timeout: TimeInterval, timeoutError: Error,
        start: @escaping @Sendable (@escaping Completion) -> @Sendable () -> Void
    ) async throws -> Value {
        let request = CancellableRequest<Value>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                request.begin(continuation, timeout: timeout, timeoutError: timeoutError, start: start)
            }
        } onCancel: {
            request.finish(.failure(CancellationError()))
        }
    }

    private func begin(
        _ continuation: CheckedContinuation<Value, Error>, timeout: TimeInterval, timeoutError: Error,
        start: @Sendable (@escaping Completion) -> @Sendable () -> Void
    ) {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(with: result)
            return
        }
        self.continuation = continuation
        lock.unlock()
        let cancel = start { [self] in finish($0) }
        let item = DispatchWorkItem { [self] in finish(.failure(timeoutError)) }
        lock.lock()
        guard let result else {
            cancelWork = cancel
            timer = item
            lock.unlock()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: item)
            return
        }
        lock.unlock()
        if case .failure = result { cancel() }
    }

    private func finish(_ outcome: Result<Value, Error>) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = outcome
        let waiting = continuation
        let cancel = cancelWork
        let pendingTimer = timer
        continuation = nil
        cancelWork = nil
        timer = nil
        lock.unlock()
        pendingTimer?.cancel()
        // Stop the work before the caller resumes, so a timed-out or cancelled download is
        // already cancelled when the scan moves on to the next photo.
        if case .failure = outcome { cancel?() }
        waiting?.resume(with: outcome)
    }
}

struct PhotoLibrary {
    /// A stuck iCloud download is skipped after this long, and reported with other skipped photos.
    static let previewTimeout: TimeInterval = 90
    static func authorize() async throws -> PHAuthorizationStatus {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            throw AppFailure.message(
                "Allow Photos access in iPhone Settings to sort and delete your originals. You can grant access to selected photos only."
            )
        }
        return status
    }
    /// Thrown when a photo is only in iCloud and the request did not allow downloading it.
    struct NotDownloaded: Error {}

    /// A preview of up to `side` points on its longest edge. Scans ask for a small one;
    /// the review screen asks for 1,024. Without `network`, a photo that is only in iCloud
    /// throws `NotDownloaded` at once instead of waiting for the download.
    static func preview(_ asset: PHAsset, side: CGFloat = 1024, network: Bool = true) async throws -> UIImage {
        let timeoutError = AppFailure.message("An iCloud photo took too long to download.")
        return try await CancellableRequest<UIImage>.run(timeout: previewTimeout, timeoutError: timeoutError) {
            complete in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            // A scan redraws the preview at its own size, so Photos need not resize it exactly.
            options.resizeMode = side <= PhotoAnalyzer.side ? .fast : .exact
            options.isNetworkAccessAllowed = network
            let manager = PHImageManager.default()
            let requestID = manager.requestImage(
                for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options
            ) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                if image == nil, !network, (info?[PHImageResultIsInCloudKey] as? Bool) == true {
                    complete(.failure(NotDownloaded()))
                } else if let error = info?[PHImageErrorKey] as? Error {
                    complete(.failure(error))
                } else if let image {
                    complete(.success(image))
                } else {
                    complete(
                        .failure(
                            AppFailure.message(
                                "An iCloud photo could not be downloaded. Check your connection and try again.")))
                }
            }
            return { manager.cancelImageRequest(requestID) }
        }
    }
    /// A video to play in a preview, downloaded from iCloud if needed. Times out like a photo.
    static func playerItem(_ identifier: String) async throws -> AVPlayerItem {
        try await loadPlayerItem(identifier).item
    }

    /// Photos hands the item over once and nothing else holds it, so it may cross to the main actor.
    private struct LoadedVideo: @unchecked Sendable { let item: AVPlayerItem }

    private static func loadPlayerItem(_ identifier: String) async throws -> LoadedVideo {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            throw AppFailure.message("This video is no longer in Photos.")
        }
        let timeoutError = AppFailure.message("An iCloud video took too long to download.")
        return try await CancellableRequest<LoadedVideo>.run(timeout: previewTimeout, timeoutError: timeoutError) {
            complete in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            let manager = PHImageManager.default()
            let requestID = manager.requestPlayerItem(forVideo: asset, options: options) { item, info in
                if let item {
                    complete(.success(LoadedVideo(item: item)))
                } else {
                    complete(
                        .failure(
                            (info?[PHImageErrorKey] as? Error)
                                ?? AppFailure.message("The video could not be loaded.")))
                }
            }
            return { manager.cancelImageRequest(requestID) }
        }
    }
    /// Deletes the extras of several groups in one Photos change, so the person confirms once.
    static func delete(_ batch: [(group: PhotoGroup, removed: [Shot])]) async throws {
        // Revalidate every kept and removed original immediately before Apple's
        // atomic change transaction. Missing/edited photos never silently pass.
        guard !batch.isEmpty else { return }
        for (group, removed) in batch {
            // A whole group may be cleared on purpose, or a large one in parts, but never by an
            // empty list or one that names a kept photo.
            guard !removed.isEmpty, removed.count <= LibraryStore.maxBatch,
                Set(removed.map(\.id)).isSubset(of: Set(group.extras.map(\.id)))
            else {
                throw AppFailure.message("Nothing to delete in one of the groups. Scan Photos again.")
            }
            guard group.shots.allSatisfy({ $0.assetIdentifier != nil }) else {
                throw AppFailure.message("These are demo photos.")
            }
        }
        // One confirmation never covers more than the app promises.
        guard batch.map(\.removed.count).reduce(0, +) <= LibraryStore.maxBatch else {
            throw AppFailure.message("Too many photos for one deletion. Delete them in parts from Ready to clear.")
        }
        let identifiers = batch.flatMap { $0.group.shots.compactMap(\.assetIdentifier) }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var assets: [String: PHAsset] = [:]
        found.enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }
        for shot in batch.flatMap(\.group.shots) {
            guard let identifier = shot.assetIdentifier, let asset = assets[identifier],
                asset.modificationDate == shot.modified
            else {
                throw AppFailure.message(
                    "A photo changed or is no longer accessible. Scan Photos again before deleting anything.")
            }
        }
        let removed = batch.flatMap(\.removed)
        let extras = removed.compactMap { $0.assetIdentifier.flatMap { assets[$0] } }
        // Favorites and edited photos are always kept, even if one became so after Pixora read it.
        if extras.contains(where: { $0.isFavorite || PhotoSizes.isEdited(PHAssetResource.assetResources(for: $0)) }) {
            throw AppFailure.message(
                "One of these photos is now a Favorite or edited, so Pixora keeps it. Scan Photos again, then delete.")
        }
        guard extras.count == removed.count, extras.allSatisfy({ $0.canPerform(.delete) }) else {
            throw AppFailure.message("Some photos cannot be deleted. They may belong to a synced or shared library.")
        }
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(extras as NSArray) }
    }
}
