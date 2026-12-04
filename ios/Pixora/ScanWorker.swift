import Foundation
import Photos

struct ScanSummary: Sendable, Equatable {
    let photos: Int
    let analysed: Int
    let skipped: Int
    let seconds: TimeInterval
    /// Time spent reading previews from Photos and analysing them, added up over all photos.
    /// Photos are read in parallel, so these sums can be longer than `seconds`.
    var fetchSeconds: TimeInterval = 0
    var analysisSeconds: TimeInterval = 0
    /// Photos that were only in iCloud and had to be downloaded.
    var inCloud: Int = 0

    /// What a tester needs: how many photos and how long, plus any that were skipped.
    var shortText: String {
        let duration = Duration.seconds(seconds.rounded()).formatted(
            .units(allowed: [.minutes, .seconds], width: .wide))
        var text = "Last scan: \(photos.formatted()) photos in \(duration)"
        if skipped > 0 { text += ". \(skipped) could not be read." }
        return text
    }
    var text: String {
        let duration = Duration.seconds(seconds.rounded()).formatted(
            .units(allowed: [.minutes, .seconds], width: .narrow))
        var parts = ["Last scan: \(photos) photos, \(analysed) analysed in \(duration)"]
        if seconds > 0, analysed > 0 {
            parts.append(String(format: "%.1f photos/s", Double(analysed) / seconds))
        }
        let busy = fetchSeconds + analysisSeconds
        if busy > 0 {
            parts.append(
                "reading \(Int((fetchSeconds / busy * 100).rounded()))%, analysis \(Int((analysisSeconds / busy * 100).rounded()))%"
            )
        }
        if inCloud > 0 { parts.append("\(inCloud) from iCloud") }
        if skipped > 0 { parts.append("\(skipped) skipped") }
        return parts.joined(separator: ", ")
    }
}

/// Reads and analyses one photo. Runs off the main actor, several at a time.
enum ScanWorker {
    /// Photos analysed at the same time. Vision and Photos each use their own threads,
    /// so a few in flight keep both busy without holding many previews in memory.
    static let width = 4
    /// Photos downloaded from iCloud at the same time. Lower, because downloads and decoding
    /// full photos keep the radio and processor busy and warm the iPhone.
    static let cloudWidth = 2

    struct Outcome: Sendable {
        let index: Int
        let result: Result<Shot, Error>
        let fetch: TimeInterval
        let analysis: TimeInterval
    }

    /// A screenshot or video, read without a preview: they are not compared with other photos,
    /// so they need no feature print or quality signals.
    static func quickShot(_ asset: PHAsset, label: String) -> Shot {
        let aspect = asset.pixelHeight > 0 ? Double(asset.pixelWidth) / Double(asset.pixelHeight) : 1
        var shot = Shot(
            id: stableID(asset.localIdentifier), assetIdentifier: asset.localIdentifier, label: label,
            created: asset.creationDate, modified: asset.modificationDate,
            signature: PhotoSignature(hash: 0, colors: [], aspect: aspect, sharpness: 0), demoImage: nil)
        let resources = PHAssetResource.assetResources(for: asset)
        shot.bytes = PhotoSizes.bytes(resources)
        shot.favorite = asset.isFavorite
        shot.edited = PhotoSizes.isEdited(resources)
        if asset.mediaType == .video {
            shot.duration = asset.duration
        } else {
            shot.screenshot = asset.mediaSubtypes.contains(.photoScreenshot)
        }
        return shot
    }

    static func analyse(_ asset: PHAsset, index: Int, network: Bool) async -> Outcome {
        if asset.mediaSubtypes.contains(.photoScreenshot) {
            return Outcome(
                index: index, result: .success(quickShot(asset, label: "Screenshot \(index + 1)")), fetch: 0,
                analysis: 0)
        }
        let begun = Date()
        var read = begun
        do {
            let preview = try await PhotoLibrary.preview(asset, side: PhotoAnalyzer.side, network: network)
            read = Date()
            try Task.checkCancellation()
            let signature = try PhotoSignature.make(preview)
            let analysis = await PhotoAnalyzer.analyze(preview)
            let features = ShotFeatures(
                printData: analysis.print.map(ShotFeatures.encode), printRevision: analysis.revision,
                burstID: asset.burstIdentifier,
                location: asset.location.map {
                    ShotFeatures.Location(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
                }, quality: analysis.quality)
            var shot = Shot(
                id: stableID(asset.localIdentifier), assetIdentifier: asset.localIdentifier,
                label: "Photo \(index + 1)",
                created: asset.creationDate, modified: asset.modificationDate, signature: signature, demoImage: nil,
                features: features)
            let resources = PHAssetResource.assetResources(for: asset)
            shot.bytes = PhotoSizes.bytes(resources)
            shot.screenshot = false
            shot.favorite = asset.isFavorite
            shot.edited = PhotoSizes.isEdited(resources)
            return Outcome(
                index: index, result: .success(shot), fetch: read.timeIntervalSince(begun),
                analysis: Date().timeIntervalSince(read))
        } catch {
            let now = Date()
            return Outcome(
                index: index, result: .failure(error), fetch: (read == begun ? now : read).timeIntervalSince(begun),
                analysis: read == begun ? 0 : now.timeIntervalSince(read))
        }
    }
}
