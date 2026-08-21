import Foundation
import XCTest
@testable import EventPipeKit

final class PersistenceTests: XCTestCase {
    func testUnsentEventsSurviveAcrossInstances() async throws {
        let directory = try makeTemporaryDirectory()

        // First "app launch": every upload fails, so nothing leaves disk.
        var failingConfig = EventPipeConfiguration.default
        failingConfig.flushInterval = 1_000
        failingConfig.storageDirectory = directory
        failingConfig.maxRetryAttempts = 100
        failingConfig.retryBaseDelay = 1_000 // park the retry far in the future
        let firstPipe = EventPipe(
            endpoint: testEndpoint,
            configuration: failingConfig,
            uploader: MockUploader(failCount: .max)
        )

        firstPipe.track("a", properties: ["n": 1])
        firstPipe.track("b")
        firstPipe.track("c", properties: ["flag": true])
        try await waitUntil { await firstPipe.core.pendingEventCount == 3 }
        await firstPipe.flush() // fails, events stay on disk

        // Second "app launch" against the same directory: healthy network.
        let uploader = MockUploader()
        var healthyConfig = EventPipeConfiguration.default
        healthyConfig.flushInterval = 1_000
        healthyConfig.storageDirectory = directory
        let secondPipe = EventPipe(
            endpoint: testEndpoint,
            configuration: healthyConfig,
            uploader: uploader
        )

        let restored = await secondPipe.core.pendingEventCount
        XCTAssertEqual(restored, 3, "queue must be rebuilt from disk")

        await secondPipe.flush()
        let events = try await uploader.uploadedEvents()
        XCTAssertEqual(events.map(\.name), ["a", "b", "c"])
        XCTAssertEqual(events[0].properties?["n"], .int(1))
        XCTAssertEqual(events[2].properties?["flag"], .bool(true))
    }

    func testDeliveredEventsAreRemovedFromDisk() async throws {
        let directory = try makeTemporaryDirectory()
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.storageDirectory = directory
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: MockUploader()
        )

        pipe.track("delivered")
        try await waitUntil { await pipe.core.pendingEventCount == 1 }
        await pipe.flush()

        let queueFile = directory.appendingPathComponent("queue.json")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: queueFile.path),
            "an empty queue must not leave a file behind"
        )
    }

    func testCorruptQueueFileReportsErrorAndStartsEmpty() async throws {
        let directory = try makeTemporaryDirectory()
        let queueFile = directory.appendingPathComponent("queue.json")
        try Data("not json{{".utf8).write(to: queueFile)

        let log = ErrorLog()
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.storageDirectory = directory
        config.onError = log.handler
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: MockUploader()
        )

        let pending = await pipe.core.pendingEventCount
        XCTAssertEqual(pending, 0)
        XCTAssertTrue(
            log.errors.contains { if case .storageFailed = $0 { return true } else { return false } },
            "corruption must be reported, not swallowed"
        )
    }
}
