import Foundation

/// A failed comparison. Only access and quota problems stop the whole queue,
/// because every remaining group would fail the same way. The web app stops on 429 and 503.
struct AIRequestFailure: LocalizedError {
    let status: Int?
    let message: String
    var stopsQueue: Bool { [401, 403, 429, 503].contains(status) }
    var errorDescription: String? { message }
}

struct AIClient {
    // These mirror MAX_PHOTOS, MAX_BODY_BYTES and the per-image check in server/ai.ts.
    static let maxPhotos = 60
    static let maxBodyBytes = 28 * 1024 * 1024
    static let maxImageCharacters = 2 * 1024 * 1024
    static let tooLargeMessage = "This group is too large for AI comparison. You can review it manually."
    let baseURL: URL
    var session: URLSession = .shared
    func compare(_ shots: [Shot], imageData: @Sendable (Shot) throws -> Data) async throws -> AIReview {
        guard (2...Self.maxPhotos).contains(shots.count) else {
            throw AIRequestFailure(
                status: nil, message: "AI supports 2–60 photos per group. You can review this group manually.")
        }
        // Backend IDs are opaque hashes. PhotoKit identifiers, names and dates
        // never leave the device. The OpenAI secret remains on the server.
        var imageCharacters = 0
        let photos = try shots.map { shot in
            try Task.checkCancellation()
            let image = "data:image/jpeg;base64," + (try imageData(shot)).base64EncodedString()
            imageCharacters += image.utf8.count
            guard image.utf8.count <= Self.maxImageCharacters, imageCharacters <= Self.maxBodyBytes else {
                throw AIRequestFailure(status: nil, message: Self.tooLargeMessage)
            }
            return ["id": shot.id, "image": image]
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/ai/best-shot"))
        request.httpMethod = "POST"
        request.timeoutInterval = 190
        let token = ServerCredential.read()
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = try JSONSerialization.data(withJSONObject: ["photos": photos])
        guard body.count <= Self.maxBodyBytes else {
            throw AIRequestFailure(status: nil, message: Self.tooLargeMessage)
        }
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 413 { throw AIRequestFailure(status: status, message: Self.tooLargeMessage) }
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            throw AIRequestFailure(
                status: status,
                message: body?["error"] ?? "The AI server is unavailable. Your picks have not changed.")
        }
        let result = try JSONDecoder().decode(AIReview.self, from: data)
        guard shots.contains(where: { $0.id == result.bestShotId }), !result.reason.isEmpty,
            ["high", "medium", "low"].contains(result.confidence)
        else { throw AppFailure.message("AI returned an invalid recommendation. Your picks have not changed.") }
        return result
    }
}
