import XCTest

@testable import Pixora

final class CancellableRequestTests: XCTestCase {
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    func testCancelEndsAStuckRequestAndCancelsItsWork() async {
        let cancelled = Flag()
        let task = Task {
            try await CancellableRequest<Int>.run(timeout: 60, timeoutError: AppFailure.message("late")) { _ in
                { cancelled.set() }
            }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        let result = await task.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertTrue(cancelled.isSet)
    }

    func testTimeoutEndsAStuckRequestAndCancelsItsWork() async {
        let cancelled = Flag()
        do {
            _ = try await CancellableRequest<Int>.run(timeout: 0.05, timeoutError: AppFailure.message("late")) { _ in
                { cancelled.set() }
            }
            XCTFail("Expected a timeout")
        } catch {
            XCTAssertEqual(error.localizedDescription, "late")
        }
        XCTAssertTrue(cancelled.isSet)
    }

    func testRepeatedCallbacksResumeOnceAndSuccessDoesNotCancel() async throws {
        let cancelled = Flag()
        let value = try await CancellableRequest<Int>.run(timeout: 60, timeoutError: AppFailure.message("late")) {
            complete in
            complete(.success(1))
            complete(.success(2))
            complete(.failure(AppFailure.message("ignored")))
            return { cancelled.set() }
        }
        XCTAssertEqual(value, 1)
        XCTAssertFalse(cancelled.isSet)
    }

    func testAlreadyCancelledTaskNeverStartsWaiting() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await CancellableRequest<Int>.run(timeout: 60, timeoutError: AppFailure.message("late")) { _ in
                {}
            }
        }
        let result = await task.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
    }
}
