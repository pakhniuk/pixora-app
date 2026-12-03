import Foundation
import UIKit
import CryptoKit

struct PhotoSignature: Codable, Sendable {
    let hash: UInt64
    let colors: [Double]
    let aspect: Double
    let sharpness: Double
    func matches(_ other: PhotoSignature) -> Bool {
        guard abs(log(aspect / other.aspect)) < 0.12,
            (hash ^ other.hash).nonzeroBitCount <= 9
        else { return false }
        var difference = 0.0
        for index in colors.indices { difference += abs(colors[index] - other.colors[index]) }
        return difference / Double(colors.count) < 22
    }
    static func make(_ image: UIImage) throws -> Self {
        guard let cg = image.cgImage else { throw AppFailure.message("This photo could not be read.") }
        var pixels = [UInt8](repeating: 0, count: 128 * 128 * 4)
        let made = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 128, height: 128))
            return true
        }
        guard made else { throw AppFailure.message("This photo could not be compared.") }
        func light(_ x: Int, _ y: Int) -> Double {
            let i = (y * 128 + x) * 4
            return Double(pixels[i]) * 0.299 + Double(pixels[i + 1]) * 0.587 + Double(pixels[i + 2]) * 0.114
        }
        var hash: UInt64 = 0
        var sharpness = 0.0
        for y in 0..<8 {
            for x in 0..<8 {
                if light(x * 14 + 7, y * 16 + 8) > light((x + 1) * 14 + 7, y * 16 + 8) {
                    hash |= UInt64(1) << (y * 8 + x)
                }
            }
        }
        var colors: [Double] = []
        for y in 0..<8 {
            for x in 0..<8 {
                let i = ((y * 16 + 8) * 128 + x * 16 + 8) * 4
                colors.append(contentsOf: pixels[i..<i + 3].map(Double.init))
            }
        }
        for y in 1..<127 {
            for x in 1..<127 {
                sharpness += abs(
                    4 * light(x, y) - light(x - 1, y) - light(x + 1, y) - light(x, y - 1) - light(x, y + 1))
            }
        }
        return Self(hash: hash, colors: colors, aspect: Double(cg.width) / Double(cg.height), sharpness: sharpness)
    }
}
struct Shot: Codable, Identifiable, Sendable {
    let id: String
    let assetIdentifier: String?
    let label: String
    let created: Date?
    let modified: Date?
    let signature: PhotoSignature
    let demoImage: String?
    /// Vision feature print, burst, place and quality signals. Nil for demo photos and old scans.
    var features: ShotFeatures? = nil
}
struct AIReview: Codable, Sendable {
    let bestShotId: String
    let reason: String
    let confidence: String
    let model: String
    let analyzedAt: String
}
struct PhotoGroup: Codable, Identifiable, Sendable {
    let id: String
    var title: String
    var shots: [Shot]
    var bestID: String
    var kept: Set<String>
    var reviewed = false
    var manuallyEdited = false
    var ai: AIReview?
    /// Why the on-device pick won, and how sure it is. Nil for groups saved before this existed.
    var localConfidence: BestShot.Confidence? = nil
    var localReasons: [String]? = nil
    var isDemo: Bool { shots.first?.demoImage != nil }
    /// A lone photo has nothing to compare, so it never joins the review queue.
    var needsReview: Bool { !reviewed && shots.count > 1 }
}
enum PhotoGrouping {
    /// Clusters and merges a finished scan away from the main actor.
    static func build(from shots: [Shot], previous: [PhotoGroup], level: SimilarityLevel = .standard) async
        -> [PhotoGroup]
    {
        merge(clusters: clusters(from: shots, level: level), previous: previous)
    }
    static func clusters(from shots: [Shot], level: SimilarityLevel = .standard) -> [[Shot]] {
        SimilarityEngine.clusters(from: shots, level: level)
    }
    /// Turns scan clusters into review groups. Photos with no similar match are left out.
    static func merge(clusters: [[Shot]], previous: [PhotoGroup]) -> [PhotoGroup] {
        let known = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A finished group keeps its original ID after its extras are deleted, so
        // its surviving photos must be recognised one by one on the next scan.
        var reviewed: [String: PhotoGroup] = [:]
        for group in previous where group.reviewed {
            for shot in group.shots { reviewed[shot.id] = group }
        }
        return clusters.filter { $0.count > 1 }.enumerated().map { index, shots in
            let id = stableID(shots.map(\.id).sorted().joined(separator: ":"))
            if let cached = known[id], zip(cached.shots, shots).allSatisfy({ $0.modified == $1.modified }),
                cached.shots.count == shots.count
            {
                return cached
            }
            let pick = BestShot.choose(shots)
            let unchangedAndReviewed = shots.allSatisfy { shot in
                reviewed[shot.id]?.shots.first(where: { $0.id == shot.id })?.modified == shot.modified
            }
            if unchangedAndReviewed, let prior = shots.first.flatMap({ reviewed[$0.id] }) {
                let ids = Set(shots.map(\.id))
                let keepsBest = ids.contains(prior.bestID)
                return PhotoGroup(
                    id: id, title: prior.title, shots: shots, bestID: keepsBest ? prior.bestID : pick.id, kept: ids,
                    reviewed: true, manuallyEdited: prior.manuallyEdited, ai: keepsBest ? prior.ai : nil)
            }
            return PhotoGroup(
                id: id, title: "Similar photos \(index + 1)", shots: shots, bestID: pick.id, kept: [pick.id],
                localConfidence: pick.confidence, localReasons: pick.reasons)
        }
    }
}
struct PendingDeletion: Codable, Sendable {
    let groupID: String
    let kept: Set<String>
    let removed: [String]
}
struct SavedLibrary: Codable, Sendable {
    var groups: [PhotoGroup]
    var pending: PendingDeletion?
}
/// Every photo from the last scan, including ones with no match, so a new similarity
/// level can regroup without reading Photos again. Saved apart from the review state,
/// because it is large and changes only when a scan finishes.
struct ScanIndex: Codable, Sendable {
    var shots: [Shot]
}
enum AppFailure: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let message) = self { return message }
        return nil
    }
}
func stableID(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
}
