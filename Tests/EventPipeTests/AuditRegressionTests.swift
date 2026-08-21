import Foundation
import XCTest
@testable import EventPipeKit

/// Uploader whose first upload blocks until the test opens the gate — lets a
/// test overlap "upload in flight" with other pipe activity deterministically.
actor GatedUploader: EventUploading {
    private(set) var uploadedBodies: [Data] = []
    private(set) var inFlightCount = 0
    private var gateOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        gateOpen = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }

    func upload(_ body: Data, to endpoint: URL) async throws {
        if !gateOpen {
            inFlightCount += 1
            await withCheckedContinuation { waiters.append($0) }
            inFlightCount -= 1
        }
        uploadedBodies.append(body)
    }

    func uploadedEvents() throws -> [Event] {
        struct Payload: Decodable { let events: [Event] }
        return try uploadedBodies.flatMap {
            try JSONDecoder().decode(Payload.self, from: $0).events
        }
    }
}

final class AuditRegressionTests: XCTestCase {
    /// B1: queue overflow while a batch is mid-upload must not cause
    /// count-based removal to discard the wrong (unsent) events.
    func testOverflowDuringUploadDoesNotDropUnsentEvents() async throws {
        let uploader = GatedUploader()
        var config = EventPipeConfiguration.default
        config.batchSize = 3
        config.maxQueuedEvents = 5
        config.flushInterval = 1_000
        config.storageDirectory = try makeTemporaryDirectory()
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: uploader
        )

        // Fill to batchSize → auto-flush starts and blocks on the gate.
        for i in 0..<3 {
            pipe.track("event_\(i)")
        }
        try await waitUntil { await uploader.inFlightCount == 1 }

        // Overflow the queue while the first batch is in flight. The cap of 5
        // evicts oldest-first, including the three in-flight events.
        for i in 3..<13 {
            pipe.track("event_\(i)")
        }
        try await waitUntil { await pipe.core.pendingEventCount == 5 }

        await uploader.open()

        // In-flight batch (3) + the five cap survivors (event_8…event_12).
        try await waitUntil(timeout: 10) {
            try await uploader.uploadedEvents().count == 8
        }
        let names = try await uploader.uploadedEvents().map(\.name)
        XCTAssertEqual(
            names,
            ["event_0", "event_1", "event_2"] + (8..<13).map { "event_\($0)" },
            "survivors of the overflow must all ship; nothing extra may be dropped"
        )
    }

    /// B2a: a batchSize forced to zero by post-init mutation must not put
    /// drain() into an infinite empty-batch loop.
    func testZeroBatchSizeIsNormalizedNotInfiniteLoop() async throws {
        let uploader = MockUploader()
        var config = EventPipeConfiguration.default
        config.batchSize = 0 // bypasses the initializer's clamp
        config.flushInterval = 1_000
        config.storageDirectory = try makeTemporaryDirectory()
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: uploader
        )

        pipe.track("survives_bad_config")
        await pipe.flush()

        let events = try await uploader.uploadedEvents()
        XCTAssertEqual(events.map(\.name), ["survives_bad_config"])
    }

    /// B2b: negative retry delays assigned after init must not trap in
    /// `Double.random(in: 0...negative)`.
    func testNegativeRetryDelayDoesNotCrash() async throws {
        let log = ErrorLog()
        var config = EventPipeConfiguration.default
        config.retryBaseDelay = -5 // bypasses the initializer's clamp
        config.retryMaxDelay = -1
        config.maxRetryAttempts = 2
        config.flushInterval = 1_000
        config.storageDirectory = try makeTemporaryDirectory()
        config.onError = log.handler
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: MockUploader(failCount: .max)
        )

        pipe.track("doomed")
        await pipe.flush()
        try await waitUntil(timeout: 10) { await pipe.core.pendingEventCount == 0 }
        XCTAssertTrue(
            log.errors.contains { if case .batchDropped = $0 { return true } else { return false } }
        )
    }

    /// Backoff must also defend itself directly against hostile inputs.
    func testBackoffToleratesNegativeInputs() {
        let delay = Backoff.delay(attempt: -3, baseDelay: -2, maxDelay: -1)
        XCTAssertGreaterThanOrEqual(delay, 0)
    }

    /// B5: `track()` immediately followed by `flush()` must include the event —
    /// the intake barrier makes this deterministic instead of a timing race.
    func testFlushImmediatelyAfterTrackIncludesTheEvent() async throws {
        for _ in 0..<20 { // hammer it: this was a race, one pass proves little
            let uploader = MockUploader()
            var config = EventPipeConfiguration.default
            config.flushInterval = 1_000
            config.storageDirectory = try makeTemporaryDirectory()
            let pipe = EventPipe(
                endpoint: testEndpoint,
                configuration: config,
                uploader: uploader
            )

            pipe.track("raced")
            await pipe.flush()

            let events = try await uploader.uploadedEvents()
            XCTAssertEqual(events.map(\.name), ["raced"])
        }
    }
}
