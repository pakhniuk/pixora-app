import Photos
import UIKit

struct PhotoLibrary {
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
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .exact
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: 1024, height: 1024), contentMode: .aspectFit, options: options
            ) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                } else if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(
                        throwing: AppFailure.message(
                            "An iCloud photo could not be downloaded. Check your connection and try again."))
                }
            }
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
