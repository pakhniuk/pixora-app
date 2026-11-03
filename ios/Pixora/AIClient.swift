import Foundation

@MainActor struct AIClient {
    let baseURL: URL
    var session: URLSession = .shared
    func compare(_ shots: [Shot], imageData: (Shot) throws -> Data) async throws -> AIReview {
        guard (2...60).contains(shots.count) else {
            throw AppFailure.message("AI supports 2–60 photos per group. You can review this group manually.")
        }
        // Backend IDs are opaque hashes. PhotoKit identifiers, names and dates
        // never leave the device. The OpenAI secret remains on the server.
        let photos = try shots.map { shot in
            ["id": shot.id, "image": "data:image/jpeg;base64," + (try imageData(shot)).base64EncodedString()]
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/ai/best-shot"))
        request.httpMethod = "POST"
        request.timeoutInterval = 190
        let token = ServerCredential.read()
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["photos": photos])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            throw AppFailure.message(body?["error"] ?? "The AI server is unavailable. Your picks have not changed.")
        }
        let result = try JSONDecoder().decode(AIReview.self, from: data)
        guard shots.contains(where: { $0.id == result.bestShotId }), !result.reason.isEmpty,
            ["high", "medium", "low"].contains(result.confidence)
        else { throw AppFailure.message("AI returned an invalid recommendation. Your picks have not changed.") }
        return result
    }
}
