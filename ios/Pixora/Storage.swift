import Foundation
import Photos

/// How much space photos take, read from the files Photos keeps for each one: the photo,
/// any edited version and a Live Photo's video. Sizes are of the originals, so with
/// Optimize iPhone Storage some of that space is in iCloud rather than on the iPhone.
enum PhotoSizes {
    struct Details: Sendable, Equatable {
        let favorite: Bool
        /// Nil when the photo's files were not read this time.
        var bytes: Int64? = nil
        var edited: Bool? = nil
    }

    /// Reads whether each photo is a favorite, and for the IDs in `files` also its size and
    /// whether it was edited, which needs its file list. Keyed by shot ID; photos that are gone
    /// are left out.
    static func read(_ identifiers: [String], files: Set<String>) -> [String: Details] {
        var details: [String: Details] = [:]
        for chunk in stride(from: 0, to: identifiers.count, by: 200).map({
            Array(identifiers[$0..<min($0 + 200, identifiers.count)])
        }) {
            let found = PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: nil)
            found.enumerateObjects { asset, _, _ in
                let id = stableID(asset.localIdentifier)
                var detail = Details(favorite: asset.isFavorite)
                if files.contains(id) {
                    let resources = PHAssetResource.assetResources(for: asset)
                    let bytes = resources.reduce(Int64(0)) { total, resource in
                        total + ((resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
                    }
                    detail.bytes = bytes > 0 ? bytes : nil
                    detail.edited = isEdited(resources)
                }
                details[id] = detail
            }
        }
        return details
    }

    /// Photos keeps the edit recipe next to an edited photo, so it can be undone.
    static func isEdited(_ resources: [PHAssetResource]) -> Bool {
        resources.contains { $0.type == .adjustmentData }
    }

    static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

extension Sequence where Element == Shot {
    /// The measured size of these photos. Photos not measured yet count as nothing.
    var bytes: Int64 { reduce(0) { $0 + ($1.bytes ?? 0) } }
}
