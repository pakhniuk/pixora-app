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
        waiting?.resume(with: outcome)
        if case .failure = outcome { cancel?() }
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
    static func preview(_ asset: PHAsset) async throws -> UIImage {
        let timeoutError = AppFailure.message("An iCloud photo took too long to download.")
        return try await CancellableRequest<UIImage>.run(timeout: previewTimeout, timeoutError: timeoutError) {
            complete in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .exact
            options.isNetworkAccessAllowed = true
            let manager = PHImageManager.default()
            let requestID = manager.requestImage(
                for: asset, targetSize: CGSize(width: 1024, height: 1024), contentMode: .aspectFit, options: options
            ) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                if let error = info?[PHImageErrorKey] as? Error {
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
    static func delete(group: PhotoGroup, removed: [Shot]) async throws {
        // Revalidate every kept and removed original immediately before Apple's
        // atomic change transaction. Missing/edited photos never silently pass.
        guard !group.kept.isEmpty, !removed.isEmpty else { throw AppFailure.message("Keep at least one photo.") }
        let identifiers = group.shots.compactMap(\.assetIdentifier)
        guard identifiers.count == group.shots.count else { throw AppFailure.message("These are demo photos.") }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var assets: [String: PHAsset] = [:]
        found.enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }
        for shot in group.shots {
            guard let identifier = shot.assetIdentifier, let asset = assets[identifier],
                asset.modificationDate == shot.modified
            else {
                throw AppFailure.message(
                    "A photo changed or is no longer accessible. Scan Photos again before deleting anything.")
            }
        }
        let extras = removed.compactMap { $0.assetIdentifier.flatMap { assets[$0] } }
        guard extras.count == removed.count, extras.allSatisfy({ $0.canPerform(.delete) }) else {
            throw AppFailure.message("Some photos cannot be deleted. They may belong to a synced or shared library.")
        }
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(extras as NSArray) }
    }
}
