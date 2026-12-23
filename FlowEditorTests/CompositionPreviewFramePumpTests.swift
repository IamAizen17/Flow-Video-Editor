import XCTest
@testable import FlowEditor

@MainActor
final class CompositionPreviewFramePumpTests: XCTestCase {
    func testPumpNeverExceedsTwoInFlightAndDropsSupersededPendingFrames() async {
        let pump = CompositionPreviewFramePump()
        var startedFrames: [Int] = []
        var maximumObservedInFlight = 0

        let operation: @MainActor (Int, UUID, UInt64) async -> Void = { frame, _, _ in
            startedFrames.append(frame)
            maximumObservedInFlight = max(maximumObservedInFlight, pump.inFlightCount)
            try? await Task.sleep(nanoseconds: 40_000_000)
        }

        pump.submit(frame: 10, operation: operation)
        pump.submit(frame: 11, operation: operation)
        pump.submit(frame: 12, operation: operation)
        pump.submit(frame: 13, operation: operation)

        try? await Task.sleep(nanoseconds: 180_000_000)

        XCTAssertLessThanOrEqual(maximumObservedInFlight, 2)
        XCTAssertEqual(pump.peakInFlightCount, 2)
        XCTAssertEqual(pump.droppedFrameCount, 1)
        XCTAssertEqual(startedFrames, [10, 11, 13])
        XCTAssertEqual(pump.inFlightCount, 0)
    }

    func testPlaybackConcurrencyKeepsOnlyNewestPendingFrame() async {
        let pump = CompositionPreviewFramePump()
        pump.setMaximumConcurrentRequests(1)
        var startedFrames: [Int] = []
        let operation: @MainActor (Int, UUID, UInt64) async -> Void = { frame, _, _ in
            startedFrames.append(frame)
            try? await Task.sleep(nanoseconds: 30_000_000)
        }

        pump.submit(frame: 20, operation: operation)
        pump.submit(frame: 21, operation: operation)
        pump.submit(frame: 20, operation: operation)
        pump.submit(frame: 22, operation: operation)
        try? await Task.sleep(nanoseconds: 110_000_000)

        XCTAssertEqual(pump.peakInFlightCount, 1)
        XCTAssertEqual(pump.droppedFrameCount, 1)
        XCTAssertEqual(startedFrames, [20, 22])
        XCTAssertEqual(pump.inFlightCount, 0)
    }

    func testCancelAllReleasesTheCurrentGenerationImmediately() async {
        let pump = CompositionPreviewFramePump()
        pump.setMaximumConcurrentRequests(1)
        let oldFrameStarted = expectation(description: "old frame starts")
        let newFrameStarted = expectation(description: "new generation starts")

        pump.submit(frame: 1) { _, _, _ in
            oldFrameStarted.fulfill()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        await fulfillment(of: [oldFrameStarted], timeout: 1.0)

        pump.cancelAll()
        XCTAssertEqual(pump.inFlightCount, 0)

        pump.submit(frame: 2) { frame, _, _ in
            XCTAssertEqual(frame, 2)
            newFrameStarted.fulfill()
        }
        await fulfillment(of: [newFrameStarted], timeout: 1.0)
    }

    func testCancelInvalidatesPendingGeneration() async {
        let pump = CompositionPreviewFramePump()
        var completedFrames: [Int] = []
        var submittedGeneration: UUID?
        pump.submit(frame: 1) { frame, generation, _ in
            submittedGeneration = generation
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            completedFrames.append(frame)
        }
        try? await Task.sleep(nanoseconds: 5_000_000)
        let oldGeneration = submittedGeneration
        pump.cancelAll()
        XCTAssertNotNil(oldGeneration)
        XCTAssertFalse(pump.isCurrent(oldGeneration ?? UUID()))
        XCTAssertEqual(pump.inFlightCount, 0)
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(pump.inFlightCount, 0)
        XCTAssertTrue(completedFrames.isEmpty)
    }
}
