import Foundation
import XCTest
@testable import EventPipeKit

/// Run this suite under the Thread Sanitizer:
/// `swift test --sanitize=thread`
final class ConcurrencyTests: XCTestCase {
    func testTrackFromManyQueuesLosesNothing() async throws {
        let queues = 8
        let eventsPerQueue = 50
        let total = queues * eventsPerQueue

        let uploader = MockUploader()
        var config = EventPipeConfiguration.default
        config.batchSize = 20
        config.flushInterval = 1_000
        config.storageDirectory = try makeTemporaryDirectory()
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: uploader
        )

        let group = DispatchGroup()
        for queueIndex in 0..<queues {
            let queue = DispatchQueue(label: "eventpipe.test.\(queueIndex)")
            group.enter()
            queue.async {
                for eventIndex in 0..<eventsPerQueue {
                    pipe.track(
                        "q\(queueIndex)_e\(eventIndex)",
                        properties: ["queue": .int(queueIndex)]
                    )
                }
                group.leave()
            }
        }
        group.wait()

        // Everything either already shipped via automatic batch flushes or is
        // still queued; drain the remainder and count.
        try await waitUntil(timeout: 15) {
            await pipe.flush()
            return try await uploader.uploadedEvents().count == total
        }

        let names = try await uploader.uploadedEvents().map(\.name)
        XCTAssertEqual(Set(names).count, total, "no duplicates, no losses")
    }

    func testTrackNeverBlocksCaller() throws {
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.storageDirectory = try makeTemporaryDirectory()
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: MockUploader()
        )

        let start = Date()
        for i in 0..<1_000 {
            pipe.track("event_\(i)")
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(
            elapsed, 1.0,
            "1000 track() calls must return in well under a second"
        )
    }

    func testDeallocationMidFlushDoesNotCrash() async throws {
        let uploader = MockUploader(failCount: 1)
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.retryBaseDelay = 0.1
        config.storageDirectory = try makeTemporaryDirectory()

        var pipe: EventPipe? = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: uploader
        )
        pipe?.track("orphan")
        try await waitUntil { await pipe!.core.pendingEventCount == 1 }

        // Kick off a flush that will fail and schedule a retry, then drop the
        // last reference while that machinery is in motion. The capture list
        // snapshots the reference weakly at Task creation, so the task never
        // touches the test's local variable concurrently.
        Task { [weak pipe] in await pipe?.flush() }
        pipe = nil

        try await Task.sleep(nanoseconds: 500_000_000)
        // Reaching this line without a crash or sanitizer report is the test.
    }

    func testTwoInstancesOverSameStorageIsSafe() async throws {
        // "Handle being initialized twice" — hosts do this by accident.
        let directory = try makeTemporaryDirectory()
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.storageDirectory = directory

        let uploaderA = MockUploader()
        let uploaderB = MockUploader()
        let pipeA = EventPipe(endpoint: testEndpoint, configuration: config, uploader: uploaderA)
        let pipeB = EventPipe(endpoint: testEndpoint, configuration: config, uploader: uploaderB)

        pipeA.track("from_a")
        pipeB.track("from_b")
        try await waitUntil { await pipeA.core.pendingEventCount == 1 }
        try await waitUntil { await pipeB.core.pendingEventCount == 1 }
        await pipeA.flush()
        await pipeB.flush()

        let delivered = try await uploaderA.uploadedEvents().count
            + (try await uploaderB.uploadedEvents().count)
        XCTAssertEqual(delivered, 2, "both instances deliver their own event")
    }
}
