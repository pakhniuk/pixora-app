import XCTest

@testable import Pixora

/// Answers every request locally so these tests can never reach a real AI server.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (([String]) -> (Int, Data))?
    nonisolated(unsafe) static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requestCount += 1
        let (status, data) = Self.handler?(Self.photoIDs(in: request)) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func photoIDs(in request: URLRequest) -> [String] {
        guard let stream = request.httpBodyStream else { return [] }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            body.append(contentsOf: buffer[0..<count])
        }
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: [[String: String]]]
        return json?["photos"]?.compactMap { $0["id"] } ?? []
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func success(bestShotID: String) -> (Int, Data) {
        let review = AIReview(
            bestShotId: bestShotID, reason: "Sharper", confidence: "high", model: "stub", analyzedAt: "now")
        return (200, try! JSONEncoder().encode(review))
    }

    static func failure(_ status: Int, _ message: String) -> (Int, Data) {
        (status, try! JSONSerialization.data(withJSONObject: ["error": message]))
    }
}

func makeShot(_ id: String, modified: Date? = Date(timeIntervalSince1970: 100), created: Date? = nil) -> Shot {
    let signature = PhotoSignature(hash: 0, colors: [Double](repeating: 1, count: 192), aspect: 1, sharpness: 1)
    return Shot(
        id: id, assetIdentifier: "asset-\(id)", label: id, created: created ?? Date(timeIntervalSince1970: 50),
        modified: modified, signature: signature, demoImage: nil)
}

func makeGroup(_ id: String, _ shotIDs: [String], reviewed: Bool = false) -> PhotoGroup {
    let shots = shotIDs.map { makeShot($0) }
    return PhotoGroup(
        id: id, title: id, shots: shots, bestID: shotIDs[0], kept: reviewed ? Set(shotIDs) : [shotIDs[0]],
        reviewed: reviewed)
}

func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
