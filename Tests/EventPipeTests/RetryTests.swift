import Foundation
import XCTest
@testable import EventPipeKit

final class RetryTests: XCTestCase {
    private func makeConfig(
        directory: URL,
        maxRetryAttempts: Int,
        log: ErrorLog
    ) -> EventPipeConfiguration {
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.storageDirectory = directory
        config.maxRetryAttempts = maxRetryAttempts
        config.retryBaseDelay = 0.1 // fast retries for tests
        config.retryMaxDelay = 0.2
        config.onError = log.handler
        return config
    }

    func testRecoversAfterTransientFailures() async throws {
        let log = ErrorLog()
        let uploader = MockUploader(failCount: 2)
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: makeConfig(
                directory: try makeTemporaryDirectory(),
                maxRetryAttempts: 5,
                log: log
            ),
            uploader: uploader
        )

        pipe.track("survivor")
        try await waitUntil { await pipe.core.pendingEventCount == 1 }
        await pipe.flush() // first failure; backoff retries take over

        try await waitUntil(timeout: 10) {
            try await uploader.uploadedEvents().map(\.name) == ["survivor"]
        }
        XCTAssertEqual(log.errors.count, 2, "each failed attempt is reported")
    }

    func testDropsBatchAfterMaxAttempts() async throws {
        let log = ErrorLog()
        let uploader = MockUploader(failCount: .max)
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: makeConfig(
                directory: try makeTemporaryDirectory(),
                maxRetryAttempts: 3,
                log: log
            ),
            uploader: uploader
        )

        pipe.track("doomed")
        try await waitUntil { await pipe.core.pendingEventCount == 1 }
        await pipe.flush()

        try await waitUntil(timeout: 10) { await pipe.core.pendingEventCount == 0 }

        let drops = log.errors.compactMap { error -> (Int, Int)? in
            if case .batchDropped(let count, let attempts) = error {
                return (count, attempts)
            }
            return nil
        }
        XCTAssertEqual(drops.count, 1)
        XCTAssertEqual(drops.first?.0, 1, "one event in the dropped batch")
        XCTAssertEqual(drops.first?.1, 3, "dropped exactly at maxRetryAttempts")
    }

    func testQueueOverflowDropsOldestAndReports() async throws {
        let log = ErrorLog()
        var config = EventPipeConfiguration.default
        config.flushInterval = 1_000
        config.batchSize = 1_000 // never auto-flush
        config.maxQueuedEvents = 10
        config.storageDirectory = try makeTemporaryDirectory()
        config.onError = log.handler
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: config,
            uploader: MockUploader()
        )

        for i in 0..<15 {
            pipe.track("event_\(i)")
        }

        try await waitUntil {
            await pipe.core.pendingEventCount == 10
        }
        let overflows = log.errors.filter {
            if case .queueOverflowed = $0 { return true } else { return false }
        }
        XCTAssertFalse(overflows.isEmpty, "overflow must be reported")
    }

    func testServerRejectionSurfacesTypedError() async throws {
        let log = ErrorLog()
        let uploader = MockUploader(
            failCount: .max,
            failure: .serverRejected(statusCode: 429)
        )
        let pipe = EventPipe(
            endpoint: testEndpoint,
            configuration: makeConfig(
                directory: try makeTemporaryDirectory(),
                maxRetryAttempts: 1,
                log: log
            ),
            uploader: uploader
        )

        pipe.track("rejected")
        try await waitUntil { await pipe.core.pendingEventCount == 1 }
        await pipe.flush()

        try await waitUntil {
            self.hasServerRejection(in: log.errors, statusCode: 429)
        }
    }

    private func hasServerRejection(in errors: [EventPipeError], statusCode: Int) -> Bool {
        errors.contains {
            if case .serverRejected(let code) = $0 { return code == statusCode }
            return false
        }
    }
}
