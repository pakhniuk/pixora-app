import Photos
import XCTest

@testable import Pixora

/// Sizes estimated without private PhotoKit keys, the words used for photos and videos, and
/// what Zoom keeps in memory.
@MainActor final class MediaDetailsTests: XCTestCase {
    // MARK: Size estimates

    func testA12MegapixelHEICIsAFewMegabytes() {
        let bytes = PhotoSizes.estimate(type: .photo, format: "public.heic", pixels: 4032 * 3024, duration: 0)
        XCTAssertTrue((2_000_000...5_000_000).contains(bytes), "\(bytes)")
    }

    func testJPEGAndPNGWeighMoreThanHEIC() {
        let pixels = 4032 * 3024
        let heic = PhotoSizes.estimate(type: .photo, format: "public.heic", pixels: pixels, duration: 0)
        let jpeg = PhotoSizes.estimate(type: .photo, format: "public.jpeg", pixels: pixels, duration: 0)
        let png = PhotoSizes.estimate(type: .photo, format: "public.png", pixels: pixels, duration: 0)
        XCTAssertLessThan(heic, jpeg)
        XCTAssertLessThan(jpeg, png)
    }

    func testAMinuteOf4KVideoIsAboutWhatApplePublishes() {
        // Apple: about 170 MB for a minute of 4K at 30 fps in HEVC.
        let bytes = PhotoSizes.estimate(
            type: .video, format: "com.apple.quicktime-movie", pixels: 3840 * 2160, duration: 60)
        XCTAssertTrue((120_000_000...260_000_000).contains(bytes), "\(bytes)")
    }

    func testALivePhotoVideoIsAboutThreeSeconds() {
        let bytes = PhotoSizes.estimate(
            type: .pairedVideo, format: "com.apple.quicktime-movie", pixels: 1440 * 1080, duration: 0)
        XCTAssertTrue((1_000_000...4_000_000).contains(bytes), "\(bytes)")
    }

    func testEditRecipesAndUnknownFilesAddNothing() {
        XCTAssertEqual(PhotoSizes.estimate(type: .adjustmentData, format: "public.xml", pixels: 0, duration: 0), 0)
        XCTAssertEqual(PhotoSizes.estimate(type: .photo, format: "public.heic", pixels: -5, duration: 0), 0)
    }

    // MARK: Words

    func testLabelsNameVideosAsVideos() {
        var video = makeShot("v")
        video.duration = 12
        XCTAssertEqual(MediaNoun.count([makeShot("a"), makeShot("b")]), "2 photos")
        XCTAssertEqual(MediaNoun.count([video]), "1 video")
        XCTAssertEqual(MediaNoun.count([makeShot("a"), video]), "2 items")
    }

    func testQueuedItemsCanBeToldApartByVoiceOver() {
        var video = makeShot("v")
        video.duration = 75
        let first = QueuedPhotoView.label(makeShot("a"), position: 0, of: 3)
        let second = QueuedPhotoView.label(makeShot("b"), position: 1, of: 3)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(first.hasPrefix("Photo 1 of 3 to clear, "))
        let clip = QueuedPhotoView.label(video, position: 2, of: 3)
        XCTAssertTrue(clip.hasPrefix("Video 3 of 3 to clear"))
        XCTAssertTrue(clip.contains("1 minute"), clip)
    }

    // MARK: Zoom memory

    func testZoomKeepsOnlyTheShownPhotoAndItsNeighbours() {
        XCTAssertEqual(GroupZoomView.window(around: 0, count: 60), [0, 1])
        XCTAssertEqual(GroupZoomView.window(around: 30, count: 60), [30, 31, 29])
        XCTAssertEqual(GroupZoomView.window(around: 59, count: 60), [59, 58])
        XCTAssertEqual(GroupZoomView.window(around: 0, count: 1), [0])
    }

    // MARK: Batch limit

    func testTheBatchLimitIsReadableOffTheMainActor() async {
        let limit = await Task.detached { LibraryStore.maxBatch }.value
        XCTAssertEqual(limit, 500)
    }
}
