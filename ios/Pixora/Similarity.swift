import Accelerate
import CoreLocation
import Foundation

/// The four named stops of the similarity slider. Each stop sets a feature-print distance,
/// a capture-time gap and a place gap at once.
///
/// Distances use Vision's own metric, the squared Euclidean distance between unit-length
/// feature prints (0 for copies, 2 for opposites). Measured on an M4 Mac with the bundled demo
/// photos: a 90% crop 0.024, a 20% shift 0.034, unrelated landscapes 0.62 to 0.98.
///
/// Calibrated on 102 labelled pairs from one iPhone library (December 2026): no pair labelled
/// "Different" sits at or below 0.20, the first appears at 0.28, and "Same scene" overlaps
/// "Different" between 0.20 and 0.60. Re-check with `scripts/analyze-calibration.py` as more
/// labels come in.
enum SimilarityLevel: String, CaseIterable, Codable, Sendable, Identifiable {
    case nearCopies
    case verySimilar
    case sameMoment
    case sameScene

    static let standard = SimilarityLevel.verySimilar
    var id: String { rawValue }

    var title: String {
        switch self {
        case .nearCopies: "Near copies"
        case .verySimilar: "Very similar"
        case .sameMoment: "Same moment"
        case .sameScene: "Same scene"
        }
    }

    var detail: String {
        switch self {
        case .nearCopies: "Bursts and shots taken a second apart."
        case .verySimilar: "The same shot with small movement."
        case .sameMoment: "A turned head, a new expression or a slightly different angle."
        case .sameScene: "A different angle, a step aside or another zoom. Review these carefully."
        }
    }

    struct Thresholds: Sendable, Equatable {
        /// A new session starts when neighbouring photos are further apart in time.
        let maxGap: TimeInterval
        /// A new session starts when neighbouring photos with a location are further apart.
        let maxMeters: Double
        /// Average distance between two clusters that may still merge.
        let distance: Double
        /// No two photos in a group may be further apart than `distance * diameter`.
        /// This stops chains such as A~B~C~D from gluing a whole evening together.
        let diameter: Double
        let maxGroupSize: Int
    }

    var thresholds: Thresholds {
        switch self {
        case .nearCopies: Thresholds(maxGap: 10, maxMeters: 50, distance: 0.03, diameter: 1.0, maxGroupSize: 60)
        case .verySimilar: Thresholds(maxGap: 60, maxMeters: 50, distance: 0.10, diameter: 1.25, maxGroupSize: 60)
        case .sameMoment: Thresholds(maxGap: 180, maxMeters: 50, distance: 0.2, diameter: 1.35, maxGroupSize: 60)
        case .sameScene: Thresholds(maxGap: 900, maxMeters: 150, distance: 0.35, diameter: 1.4, maxGroupSize: 40)
        }
    }
}

/// Groups shots by capture session, then by average-linkage clustering with a diameter limit.
/// The result does not depend on the order shots are passed in.
enum SimilarityEngine {
    /// A session larger than this is split by time, so clustering cost stays bounded.
    static let maxSessionSize = 300

    static func clusters(from shots: [Shot], level: SimilarityLevel) -> [[Shot]] {
        let limits = level.thresholds
        var result: [[Shot]] = []
        for session in sessions(from: shots, limits: limits) {
            result += cluster(session, limits: limits)
        }
        return mergeBursts(result).sorted { order($0[0], $1[0]) }
    }

    /// Splits shots into runs taken close together in time and place.
    static func sessions(from shots: [Shot], limits: SimilarityLevel.Thresholds) -> [[Shot]] {
        let sorted = shots.sorted(by: order)
        var sessions: [[Shot]] = []
        var current: [Shot] = []
        for shot in sorted {
            if let last = current.last,
                current.count >= maxSessionSize
                    || !sameBurst(last, shot)
                        && (gap(last, shot) > limits.maxGap || meters(last, shot).map { $0 > limits.maxMeters } == true)
            {
                sessions.append(current)
                current = []
            }
            current.append(shot)
        }
        if !current.isEmpty { sessions.append(current) }
        return sessions
    }

    /// Average-linkage agglomerative clustering inside one session.
    static func cluster(_ shots: [Shot], limits: SimilarityLevel.Thresholds) -> [[Shot]] {
        let count = shots.count
        guard count > 1 else { return shots.map { [$0] } }
        var average = [[Double]](repeating: [Double](repeating: 0, count: count), count: count)
        for i in 0..<count {
            for j in (i + 1)..<count {
                let d = distance(shots[i], shots[j])
                average[i][j] = d
                average[j][i] = d
            }
        }
        // `widest` holds the largest pairwise distance between two clusters (complete linkage).
        var widest = average
        var members: [[Int]?] = (0..<count).map { [$0] }
        let maxWidth = limits.distance * limits.diameter
        while true {
            var best: (i: Int, j: Int, d: Double)?
            for i in 0..<count {
                guard let a = members[i] else { continue }
                for j in (i + 1)..<count {
                    guard let b = members[j], a.count + b.count <= limits.maxGroupSize else { continue }
                    let d = average[i][j]
                    guard d <= limits.distance, widest[i][j] <= maxWidth else { continue }
                    if best == nil || d < best!.d { best = (i, j, d) }
                }
            }
            guard let (i, j, _) = best, let a = members[i], let b = members[j] else { break }
            let sizeA = Double(a.count)
            let sizeB = Double(b.count)
            for k in 0..<count where k != i && k != j && members[k] != nil {
                let merged = (sizeA * average[i][k] + sizeB * average[j][k]) / (sizeA + sizeB)
                average[i][k] = merged
                average[k][i] = merged
                let wide = max(widest[i][k], widest[j][k])
                widest[i][k] = wide
                widest[k][i] = wide
            }
            members[i] = a + b
            members[j] = nil
        }
        return members.compactMap { $0 }.map { $0.sorted().map { shots[$0] } }
    }

    /// Distance between two shots in Vision's metric: near 0 for copies, above 0.5 for unrelated
    /// photos. Uses the feature print when both shots have one, otherwise the older
    /// hash-and-colour signature scaled so the old match rule sits exactly at "Very similar".
    static func distance(_ a: Shot, _ b: Shot) -> Double {
        var value: Double
        if let x = a.features?.vector, let y = b.features?.vector, x.count == y.count, !x.isEmpty {
            value = Double(vDSP.distanceSquared(x, y))
        } else {
            let bits = Double((a.signature.hash ^ b.signature.hash).nonzeroBitCount)
            var colour = 0.0
            let channels = min(a.signature.colors.count, b.signature.colors.count)
            for index in 0..<channels { colour += abs(a.signature.colors[index] - b.signature.colors[index]) }
            colour = channels > 0 ? colour / Double(channels) : 0
            // 9 differing bits or a colour difference of 22 both map to the "Very similar" distance.
            value = max(bits / 9, colour / 22) * SimilarityLevel.verySimilar.thresholds.distance
            // The old signature only matched frames of the same shape.
            if abs(log(a.signature.aspect / b.signature.aspect)) >= 0.12 { value += 0.5 }
        }
        // Feature prints get no orientation penalty: in calibration, both portrait and landscape
        // pairs of the same moment were labelled similar.
        return value
    }

    /// Frames of one burst always end up in the same group.
    static func mergeBursts(_ clusters: [[Shot]]) -> [[Shot]] {
        var parent = Array(clusters.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { index = parent[index] }
            return index
        }
        var firstWithBurst: [String: Int] = [:]
        for (index, cluster) in clusters.enumerated() {
            for burst in Set(cluster.compactMap { $0.features?.burstID }) {
                if let other = firstWithBurst[burst] {
                    let (a, b) = (root(other), root(index))
                    if a != b { parent[max(a, b)] = min(a, b) }
                } else {
                    firstWithBurst[burst] = index
                }
            }
        }
        var merged: [Int: [Shot]] = [:]
        for (index, cluster) in clusters.enumerated() { merged[root(index), default: []] += cluster }
        return merged.keys.sorted().map { merged[$0]!.sorted(by: order) }
    }

    private static func order(_ a: Shot, _ b: Shot) -> Bool {
        let x = a.created ?? .distantPast
        let y = b.created ?? .distantPast
        return x == y ? a.id < b.id : x < y
    }

    private static func gap(_ a: Shot, _ b: Shot) -> TimeInterval {
        abs((a.created ?? .distantPast).timeIntervalSince(b.created ?? .distantPast))
    }

    private static func sameBurst(_ a: Shot, _ b: Shot) -> Bool {
        guard let x = a.features?.burstID else { return false }
        return x == b.features?.burstID
    }

    private static func meters(_ a: Shot, _ b: Shot) -> Double? {
        guard let x = a.features?.location, let y = b.features?.location else { return nil }
        return CLLocation(latitude: x.latitude, longitude: x.longitude)
            .distance(from: CLLocation(latitude: y.latitude, longitude: y.longitude))
    }
}
