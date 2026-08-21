import Foundation
import XCTest
@testable import EventPipeKit

final class BatchingTests: XCTestCase {
    private func makePipe(
        batchSize: Int,
        uploader: MockUploader
    ) throws -> EventPipe {
        var config = EventPipeConfiguration.default
        config.batchSize = batchSize
        config.flushInterval = 1_000 // keep the timer out of these tests
        config.storageDirectory = try makeTemporaryDirectory()
        return EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: uploader
        )
    }

    func testReachingBatchSizeTriggersAutomaticFlush() async throws {
        let uploader = MockUploader()
        let pipe = try makePipe(batchSize: 5, uploader: uploader)

        for i in 0..<5 {
            pipe.track("event_\(i)", properties: ["index": .int(i)])
        }

        try await waitUntil {
            try await uploader.uploadedEvents().count == 5
        }
        let names = try await uploader.uploadedEvents().map(\.name)
        XCTAssertEqual(names, (0..<5).map { "event_\($0)" }, "FIFO order must hold")
    }

    func testBelowThresholdNothingSendsUntilExplicitFlush() async throws {
        let uploader = MockUploader()
        let pipe = try makePipe(batchSize: 100, uploader: uploader)

        pipe.track("only_one")

        try await waitUntil { await pipe.core.pendingEventCount == 1 }
        let sentBefore = await uploader.uploadedBodies.count
        XCTAssertEqual(sentBefore, 0)

        await pipe.flush()
        let events = try await uploader.uploadedEvents()
        XCTAssertEqual(events.map(\.name), ["only_one"])
        let pending = await pipe.core.pendingEventCount
        XCTAssertEqual(pending, 0)
    }

    func testLargeBacklogDrainsInBatchSizeChunks() async throws {
        let uploader = MockUploader()
        let pipe = try makePipe(batchSize: 10, uploader: uploader)

        for i in 0..<25 {
            pipe.track("event_\(i)")
        }
        try await waitUntil(timeout: 10) {
            await pipe.flush()
            return try await uploader.uploadedEvents().count == 25
        }

        struct Payload: Decodable { let events: [Event] }
        for body in await uploader.uploadedBodies {
            let batch = try JSONDecoder().decode(Payload.self, from: body)
            XCTAssertLessThanOrEqual(
                batch.events.count, 10,
                "no batch may exceed batchSize"
            )
        }
        let names = try await uploader.uploadedEvents().map(\.name)
        XCTAssertEqual(names, (0..<25).map { "event_\($0)" }, "FIFO across batches")
    }

    func testTimedFlushSendsStragglers() async throws {
        let uploader = MockUploader()
        var config = EventPipeConfiguration.default
        config.batchSize = 100
        config.flushInterval = 1 // shortest allowed
        config.storageDirectory = try makeTemporaryDirectory()
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: uploader
        )

        pipe.track("straggler")

        try await waitUntil(timeout: 10) {
            try await uploader.uploadedEvents().map(\.name) == ["straggler"]
        }
        _ = pipe // keep alive until the timer fires
    }
}
