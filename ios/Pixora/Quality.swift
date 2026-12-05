import CoreML
import Foundation
import UIKit
import Vision

/// What the scan learns about one photo beyond the old hash signature.
struct ShotFeatures: Codable, Sendable, Equatable {
    struct Location: Codable, Sendable, Equatable {
        let latitude: Double
        let longitude: Double
    }
    /// Vision feature print, stored as little-endian Float32 so the saved library stays compact.
    var printData: Data?
    /// Vision revision of the feature print. Prints from different revisions cannot be compared.
    var printRevision: String?
    var burstID: String?
    var location: Location?
    var quality: QualitySignals?

    var vector: [Float]? {
        guard let printData, !printData.isEmpty else { return nil }
        return printData.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    static func encode(_ vector: [Float]) -> Data {
        vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// On-device quality signals for one photo. Missing values mean the signal was unavailable.
struct QualitySignals: Codable, Sendable, Equatable {
    /// Log variance of the Laplacian in the face or centre region. Higher is sharper.
    var sharpness: Double
    /// 1 is a well exposed subject; clipped highlights, crushed shadows or a dark mean lower it.
    var exposure: Double
    /// Vision aesthetics overall score, from -1 to 1.
    var aesthetics: Double?
    /// Screenshots, receipts and documents.
    var isUtility: Bool = false
    /// Area-weighted Vision face capture quality, 0 to 1.
    var faceQuality: Double?
    /// Share of large faces whose eyes look open, 0 to 1.
    var eyesOpen: Double?
    /// Share of the frame taken by the largest face.
    var faceArea: Double = 0
    /// The largest face touches the frame edge.
    var cropped: Bool = false
}

/// Picks the default best shot in a group from on-device signals.
enum BestShot {
    enum Confidence: String, Codable, Sendable {
        case high, medium, low
    }

    struct Pick: Sendable, Equatable {
        let id: String
        let confidence: Confidence
        /// Short, user-facing reasons such as "Eyes open".
        let reasons: [String]
    }

    /// A face larger than this share of the frame makes the group a people group.
    static let peopleFaceArea = 0.02

    static func choose(_ shots: [Shot]) -> Pick {
        precondition(!shots.isEmpty)
        if shots.count == 1 { return Pick(id: shots[0].id, confidence: .high, reasons: []) }
        let signals = shots.map { $0.features?.quality }
        // Old scans and demo photos have no signals, so they fall back to the old sharpness rule.
        guard signals.allSatisfy({ $0 != nil }) else {
            let best = shots.max { $0.signature.sharpness < $1.signature.sharpness }!
            return Pick(id: best.id, confidence: .medium, reasons: ["Sharpest"])
        }
        let q = signals.map { $0! }
        let people = q.contains { $0.faceArea >= peopleFaceArea }
        let sharp = normalized(q.map(\.sharpness), scale: Scale.sharpness)
        let exposure = normalized(q.map(\.exposure), scale: Scale.exposure)
        let aesthetics = normalized(q.map { $0.aesthetics ?? 0 }, scale: Scale.aesthetics)
        let face = normalized(q.map { $0.faceQuality ?? 0 }, scale: Scale.faceQuality)
        let eyes = q.map { $0.eyesOpen ?? 1 }
        var scores: [Double] = []
        for i in q.indices {
            let cropped = q[i].cropped ? 1.0 : 0
            let utility = q[i].isUtility ? 0.15 : 0
            let score =
                people
                ? 0.25 * face[i] + 0.20 * eyes[i] + 0.20 * sharp[i] + 0.10 * exposure[i] + 0.10 * aesthetics[i]
                    + 0.05 * (1 - cropped) - utility
                : 0.30 * sharp[i] + 0.20 * exposure[i] + 0.25 * aesthetics[i] + 0.10 * (1 - cropped) - utility
            scores.append(score)
        }
        // Hard rules: closed eyes, or twice the blur of a near-identical frame, cannot win
        // while a frame without that problem exists. Blur is compared only between frames whose
        // content matches: with a different composition, the measured region holds different
        // things, and in calibration the "blurrier" frame was the person's pick 10 times in 15.
        let sameContent = SimilarityLevel.verySimilar.thresholds.distance
        let eligible = q.indices.filter { i in
            let eyesOK = !people || eyes[i] >= 0.99 || !eyes.contains { $0 >= 0.99 }
            // Sharpness is a log value, so log(2) lower is "twice as blurry".
            let sharpOK = !q.indices.contains { j in
                j != i && q[j].sharpness - q[i].sharpness >= log(2.0)
                    && SimilarityEngine.distance(shots[i], shots[j]) <= sameContent
            }
            return eyesOK && sharpOK
        }
        let candidates = eligible.isEmpty ? Array(q.indices) : eligible
        let ranked = candidates.sorted { a, b in
            scores[a] == scores[b] ? q[a].sharpness > q[b].sharpness : scores[a] > scores[b]
        }
        let winner = ranked[0]
        let others = q.indices.filter { $0 != winner }
        let runnerUp = others.map { scores[$0] }.max() ?? scores[winner]
        let margin = scores[winner] - runnerUp
        // In calibration (81 pairs a person chose between), no weighting of these signals agreed
        // with the person much better than chance, so a score lead alone never means "high".
        // High is kept for a visible defect in every other frame: closed eyes, or much more blur
        // than a near-identical frame.
        let othersDefective = !others.isEmpty && others.allSatisfy { !eligible.contains($0) }
        var confidence: Confidence = othersDefective ? .high : margin >= 0.05 ? .medium : .low
        if people && q[winner].faceArea < 0.01 && !othersDefective { confidence = .low }
        // A reason is shown only when the winner leads on it by a visible amount.
        func leads(_ values: [Double]) -> Bool {
            others.allSatisfy { values[winner] - values[$0] >= 0.2 }
        }
        var reasons: [String] = []
        if people && eyes[winner] >= 0.99 && eyes.contains(where: { $0 < 0.99 }) { reasons.append("Eyes open") }
        if leads(sharp) { reasons.append(people ? "Sharpest face" : "Sharpest") }
        if leads(exposure) { reasons.append("Best exposure") }
        if people && leads(face) { reasons.append("Best face capture") }
        if leads(aesthetics) { reasons.append("Best overall look") }
        return Pick(id: shots[winner].id, confidence: confidence, reasons: reasons)
    }

    /// How large a difference in each signal counts as a full step. Fixed scales replace
    /// min-max scaling, which turned a tiny difference between two frames into a full lead.
    enum Scale {
        static let sharpness = 1.5
        static let exposure = 0.3
        static let aesthetics = 0.5
        static let faceQuality = 0.3
    }

    /// 1 for the best frame in the group, lower by the difference measured in `scale` steps.
    static func normalized(_ values: [Double], scale: Double) -> [Double] {
        guard let high = values.max() else { return [] }
        return values.map { max(0, 1 - (high - $0) / scale) }
    }
}

/// Runs Vision and pixel measurements on one preview. Every step except the feature print
/// is optional, so one unavailable request never drops a photo from the scan.
enum PhotoAnalyzer {
    /// Longest side of the image measured. Feature prints downscale internally anyway.
    static let side: CGFloat = 512
    /// Eye height to width above this counts as open. Starting value, to be calibrated.
    static let openEyeRatio = 0.18

    static func analyze(_ image: UIImage) async -> (print: [Float]?, revision: String?, quality: QualitySignals?) {
        guard let cg = upright(image) else { return (nil, nil, nil) }
        let size = CGSize(width: cg.width, height: cg.height)
        // The three requests are independent, so Vision can run them at the same time.
        async let observation = try? prepared(GenerateImageFeaturePrintRequest()).perform(on: cg)
        async let scores = try? prepared(CalculateImageAestheticsScoresRequest()).perform(on: cg)
        async let faces = try? prepared(DetectFaceLandmarksRequest()).perform(on: cg)
        let vector = await observation.map(floats)
        let aesthetics = await scores
        let landmarks = await faces ?? []
        // Capture quality only describes faces, so photos without people skip it.
        let captures =
            landmarks.isEmpty ? [] : (try? await prepared(DetectFaceCaptureQualityRequest()).perform(on: cg)) ?? []

        let largest = landmarks.max { area($0.boundingBox) < area($1.boundingBox) }
        var region = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        var cropped = false
        if let largest {
            let box = largest.boundingBox.cgRect
            cropped = box.minX <= 0.01 || box.minY <= 0.01 || box.maxX >= 0.99 || box.maxY >= 0.99
            region = box.insetBy(dx: -box.width * 0.2, dy: -box.height * 0.2)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        // Vision boxes start at the lower left; pixel rows start at the top.
        let pixels = CGRect(
            x: region.minX * size.width, y: (1 - region.maxY) * size.height, width: region.width * size.width,
            height: region.height * size.height)
        let (sharpness, exposure) = measure(cg, in: pixels.integral)

        let bigFaces = landmarks.filter { area($0.boundingBox) >= 0.01 }
        let eyesOpen: Double? =
            bigFaces.isEmpty
            ? nil : Double(bigFaces.filter { eyesAreOpen($0, in: size) }.count) / Double(bigFaces.count)
        let weighted = captures.compactMap { face in
            face.captureQuality.map { (Double($0.score), area(face.boundingBox)) }
        }
        let totalArea = weighted.map(\.1).reduce(0, +)
        let faceQuality = totalArea > 0 ? weighted.map { $0.0 * $0.1 }.reduce(0, +) / totalArea : nil

        let quality = QualitySignals(
            sharpness: sharpness, exposure: exposure, aesthetics: aesthetics.map { Double($0.overallScore) },
            isUtility: aesthetics?.isUtility ?? false, faceQuality: faceQuality, eyesOpen: eyesOpen,
            faceArea: largest.map { area($0.boundingBox) } ?? 0, cropped: cropped)
        return (vector, vector == nil ? nil : "featureprint-r2", quality)
    }

    /// The simulator cannot create a GPU or Neural Engine context for Vision models,
    /// so it runs them on the CPU. Devices keep Vision's own choice.
    private static func prepared<R: ImageProcessingRequest>(_ request: R) -> R {
        #if targetEnvironment(simulator)
            var request = request
            for (stage, devices) in request.supportedComputeStageDevices {
                if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) {
                    request.setComputeDevice(cpu, for: stage)
                }
            }
            return request
        #else
            return request
        #endif
    }

    /// Redraws the preview upright at `side` pixels, so pixel rows and Vision boxes agree.
    static func upright(_ image: UIImage) -> CGImage? {
        let scale = min(1, side / max(image.size.width, image.size.height))
        let target = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        guard target.width >= 1, target.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }.cgImage
    }

    private static func floats(_ observation: FeaturePrintObservation) -> [Float] {
        observation.data.withUnsafeBytes { raw in
            switch observation.elementType {
            case .double: raw.bindMemory(to: Double.self).map(Float.init)
            default: Array(raw.bindMemory(to: Float.self))
            }
        }
    }

    private static func area(_ box: NormalizedRect) -> Double {
        Double(box.width * box.height)
    }

    private static func eyesAreOpen(_ face: FaceObservation, in size: CGSize) -> Bool {
        guard let landmarks = face.landmarks else { return true }
        let ratios = [landmarks.leftEye, landmarks.rightEye].compactMap { eye -> Double? in
            let points = eye.pointsInImageCoordinates(size)
            guard points.count >= 4, let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(), maxX - minX > 0
            else { return nil }
            return Double((maxY - minY) / (maxX - minX))
        }
        guard !ratios.isEmpty else { return true }
        return ratios.reduce(0, +) / Double(ratios.count) >= openEyeRatio
    }

    /// Log variance of the Laplacian and an exposure score for one pixel region.
    static func measure(_ image: CGImage, in region: CGRect) -> (sharpness: Double, exposure: Double) {
        let width = image.width
        let height = image.height
        var gray = [UInt8](repeating: 0, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return (0, 0) }
        let x0 = max(1, Int(region.minX))
        let x1 = min(width - 1, Int(region.maxX))
        let y0 = max(1, Int(region.minY))
        let y1 = min(height - 1, Int(region.maxY))
        guard x1 > x0, y1 > y0 else { return (0, 0) }
        var sum = 0.0
        var squares = 0.0
        var light = 0.0
        var clipped = 0
        var count = 0
        for y in y0..<y1 {
            let row = y * width
            for x in x0..<x1 {
                let centre = Double(gray[row + x])
                let laplacian =
                    4 * centre - Double(gray[row + x - 1]) - Double(gray[row + x + 1]) - Double(gray[row - width + x])
                    - Double(gray[row + width + x])
                sum += laplacian
                squares += laplacian * laplacian
                light += centre
                if centre <= 5 || centre >= 250 { clipped += 1 }
                count += 1
            }
        }
        let n = Double(count)
        let variance = max(0, squares / n - (sum / n) * (sum / n))
        let mean = light / n / 255
        let exposure = max(0, min(1, 1 - Double(clipped) / n * 4 - abs(mean - 0.5) * 1.2))
        return (log(1 + variance), exposure)
    }
}
