import Foundation
import Photos

/// How much space photos take, estimated from the files Photos keeps for each one: the photo,
/// any edited version and a Live Photo's video. Photos has no public API for a file's size,
/// so each file is estimated from its format, pixel size and length; every size on screen
/// says "about". Sizes are of the originals, so with Optimize iPhone Storage some of that
/// space is in iCloud rather than on the iPhone.
enum PhotoSizes {
    struct Details: Sendable, Equatable {
        let favorite: Bool
        /// Nil when the photo's files were not read this time.
        var bytes: Int64? = nil
        var edited: Bool? = nil
        var screenshot: Bool? = nil
    }

    /// Reads whether each photo is a favorite or a screenshot, and for the IDs in `files` also its size and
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
                detail.screenshot = asset.mediaSubtypes.contains(.photoScreenshot)
                if files.contains(id) {
                    let resources = PHAssetResource.assetResources(for: asset)
                    detail.bytes = bytes(asset, resources)
                    detail.edited = isEdited(resources)
                }
                details[id] = detail
            }
        }
        return details
    }

    /// How many photos and videos a scan reads: the same fetch as the scan, burst frames included.
    static func accessibleCount() -> Int {
        let options = PHFetchOptions()
        options.includeAllBurstAssets = true
        return PHAsset.fetchAssets(with: .image, options: options).count
            + PHAsset.fetchAssets(with: .video, options: options).count
    }

    /// The estimated size of all of a photo's or video's files. Nothing is downloaded or read.
    static func bytes(_ asset: PHAsset, _ resources: [PHAssetResource]) -> Int64? {
        let total = resources.reduce(Int64(0)) { total, resource in
            var pixels = resource.pixelWidth * resource.pixelHeight
            // Photos leaves the size out for some files: a Live Photo's video is about 1440 by
            // 1080, and any other file is as large as the photo or video itself.
            if pixels == 0 {
                let paired = [.pairedVideo, .fullSizePairedVideo, .adjustmentBasePairedVideo].contains(resource.type)
                pixels = paired ? 1440 * 1080 : asset.pixelWidth * asset.pixelHeight
            }
            return total
                + estimate(
                    type: resource.type, format: resource.uniformTypeIdentifier, pixels: pixels,
                    duration: asset.duration)
        }
        return total > 0 ? total : nil
    }

    /// Bytes for one file. Rates are typical of iPhone files: HEIC about a quarter of a byte per
    /// pixel, JPEG more, PNG screenshots and RAW much more; video about 0.4 bytes per pixel each
    /// second, which matches Apple's figures for HEVC at 1080p and 4K. A Live Photo's video
    /// lasts about three seconds.
    static func estimate(type: PHAssetResourceType, format: String, pixels: Int, duration: TimeInterval) -> Int64 {
        let pixels = Double(max(pixels, 0))
        let format = format.lowercased()
        switch type {
        case .photo, .fullSizePhoto, .alternatePhoto, .adjustmentBasePhoto:
            let perPixel: Double =
                if format.contains("heic") || format.contains("heif") { 0.25 } else if format.contains("png") {
                    0.6
                } else if format.contains("raw") || format.contains("dng") { 1.8 } else { 0.4 }
            return Int64(pixels * perPixel)
        case .video, .fullSizeVideo, .adjustmentBaseVideo:
            return Int64(pixels * 0.4 * max(duration, 0))
        case .pairedVideo, .fullSizePairedVideo, .adjustmentBasePairedVideo:
            return Int64(pixels * 0.4 * 3)
        default:
            return 0
        }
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
