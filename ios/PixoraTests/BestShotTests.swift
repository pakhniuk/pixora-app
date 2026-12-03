import XCTest

@testable import Pixora

private func shot(_ id: String, _ quality: QualitySignals?) -> Shot {
    Shot(
        id: id, assetIdentifier: nil, label: id, created: nil, modified: nil,
        signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: id == "fallback" ? 9 : 1),
        demoImage: nil, features: ShotFeatures(quality: quality))
}

private func portrait(sharp: Double, eyes: Double, face: Double = 0.5) -> QualitySignals {
    QualitySignals(
        sharpness: sharp, exposure: 0.8, aesthetics: 0, faceQuality: face, eyesOpen: eyes, faceArea: 0.1)
}

final class BestShotTests: XCTestCase {
    func testClosedEyesCannotWinWhileOpenEyesExist() {
        let pick = BestShot.choose([
            shot("closed", portrait(sharp: 6, eyes: 0, face: 0.9)),
            shot("open", portrait(sharp: 5.8, eyes: 1, face: 0.6)),
        ])
        XCTAssertEqual(pick.id, "open")
        XCTAssertTrue(pick.reasons.contains("Eyes open"))
    }

    func testMuchBlurrierFrameCannotWin() {
        let pick = BestShot.choose([
            shot("blurry", portrait(sharp: 3, eyes: 1, face: 1)),
            shot("sharp", portrait(sharp: 6, eyes: 1, face: 0.2)),
            shot("ok", portrait(sharp: 5.5, eyes: 1, face: 0.3)),
        ])
        XCTAssertNotEqual(pick.id, "blurry")
    }

    func testClearWinnerIsHighConfidence() {
        let good = QualitySignals(sharpness: 7, exposure: 0.9, aesthetics: 0.6)
        let poor = QualitySignals(sharpness: 4, exposure: 0.3, aesthetics: -0.4)
        let pick = BestShot.choose([shot("poor", poor), shot("good", good)])
        XCTAssertEqual(pick.id, "good")
        XCTAssertEqual(pick.confidence, .high)
    }

    func testSmallLeadWithoutADefectIsNotHighConfidence() {
        let a = QualitySignals(sharpness: 6.6, exposure: 0.85, aesthetics: 0.4)
        let b = QualitySignals(sharpness: 6.4, exposure: 0.8, aesthetics: 0.35)
        let pick = BestShot.choose([shot("a", a), shot("b", b)])
        XCTAssertEqual(pick.id, "a")
        XCTAssertNotEqual(pick.confidence, .high)
        XCTAssertTrue(pick.reasons.isEmpty, "a lead this small is not worth explaining")
    }

    func testClosedEyesInTheOtherFrameIsHighConfidence() {
        let pick = BestShot.choose([
            shot("closed", portrait(sharp: 6, eyes: 0, face: 0.6)),
            shot("open", portrait(sharp: 6, eyes: 1, face: 0.6)),
        ])
        XCTAssertEqual(pick.id, "open")
        XCTAssertEqual(pick.confidence, .high)
    }

    func testBlurIsNotADefectWhenTheContentDiffers() {
        func framed(_ id: String, _ quality: QualitySignals, _ angle: Float) -> Shot {
            Shot(
                id: id, assetIdentifier: nil, label: id, created: nil, modified: nil,
                signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 1), demoImage: nil,
                features: ShotFeatures(
                    printData: ShotFeatures.encode([cos(angle), sin(angle)]), quality: quality))
        }
        // Squared distance between the two prints is about 0.3: the same scene, framed differently.
        let detailed = framed("detailed", QualitySignals(sharpness: 7.5, exposure: 0.8, aesthetics: 0.2), 0)
        let liked = framed("liked", QualitySignals(sharpness: 6.5, exposure: 0.8, aesthetics: 0.6), 0.55)
        XCTAssertNotEqual(BestShot.choose([detailed, liked]).confidence, .high)
    }

    func testNearTieIsLowConfidence() {
        let a = QualitySignals(sharpness: 6, exposure: 0.8, aesthetics: 0.2)
        let b = QualitySignals(sharpness: 6, exposure: 0.8, aesthetics: 0.2)
        XCTAssertEqual(BestShot.choose([shot("a", a), shot("b", b)]).confidence, .low)
    }

    func testUtilityShotLosesToAPhoto() {
        let screenshot = QualitySignals(sharpness: 6, exposure: 0.8, aesthetics: 0.1, isUtility: true)
        let photo = QualitySignals(sharpness: 6, exposure: 0.8, aesthetics: 0.1)
        XCTAssertEqual(BestShot.choose([shot("screenshot", screenshot), shot("photo", photo)]).id, "photo")
    }

    func testShotsWithoutSignalsFallBackToSharpness() {
        let pick = BestShot.choose([shot("other", nil), shot("fallback", nil)])
        XCTAssertEqual(pick.id, "fallback")
        XCTAssertEqual(pick.confidence, .medium)
    }

    func testNewGroupRecordsLocalConfidence() {
        let good = QualitySignals(sharpness: 7, exposure: 0.9, aesthetics: 0.6)
        let poor = QualitySignals(sharpness: 4, exposure: 0.3, aesthetics: -0.4)
        let group = PhotoGrouping.merge(clusters: [[shot("poor", poor), shot("good", good)]], previous: [])[0]
        XCTAssertEqual(group.bestID, "good")
        XCTAssertEqual(group.kept, ["good"])
        XCTAssertEqual(group.localConfidence, .high)
    }

    func testAnalyzerMeasuresSharpAboveBlurred() throws {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let stripes = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.black.setFill()
            for x in stride(from: 0, to: 256, by: 8) { context.fill(CGRect(x: x, y: 0, width: 4, height: 256)) }
        }
        let flat = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let region = CGRect(x: 0, y: 0, width: 256, height: 256)
        let sharp = PhotoAnalyzer.measure(try XCTUnwrap(stripes.cgImage), in: region)
        let soft = PhotoAnalyzer.measure(try XCTUnwrap(flat.cgImage), in: region)
        XCTAssertGreaterThan(sharp.sharpness, soft.sharpness)
        XCTAssertGreaterThan(soft.exposure, 0.8)
    }
}

final class PhotoAnalyzerVisionTests: XCTestCase {
    /// Vision models give degenerate feature prints in the simulator (every photo comes out the
    /// same), so similarity must be measured on a device or a Mac. This checks only that the
    /// analyzer runs end to end and returns a print and quality signals.
    func testAnalyzerReturnsAPrintAndSignals() async throws {
        let lake = try XCTUnwrap(
            Bundle.main.path(forResource: "lake", ofType: "jpg").flatMap(UIImage.init(contentsOfFile:)))
        let result = await PhotoAnalyzer.analyze(lake)
        XCTAssertEqual(result.print?.count, 768)
        XCTAssertNotNil(result.quality)
    }
}
