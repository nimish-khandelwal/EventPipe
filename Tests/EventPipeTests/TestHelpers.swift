//
//  TestHelpers.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import Foundation
import XCTest
@testable import EventPipeKit

/// Scriptable uploader: fails the first `failCount` uploads, succeeds after.
actor MockUploader: EventUploading {
    private(set) var uploadedBodies: [Data] = []
    private var failuresRemaining: Int
    private let failure: EventPipeError

    init(failCount: Int = 0, failure: EventPipeError = .serverRejected(statusCode: 500)) {
        self.failuresRemaining = failCount
        self.failure = failure
    }

    func upload(_ body: Data, to endpoint: URL) async throws {
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw failure
        }
        uploadedBodies.append(body)
    }

    /// All events across all delivered batches, decoded from the wire format.
    func uploadedEvents() throws -> [Event] {
        struct Payload: Decodable { let events: [Event] }
        return try uploadedBodies.flatMap {
            try JSONDecoder().decode(Payload.self, from: $0).events
        }
    }
}

/// Thread-safe collector for `onError` callbacks.
final class ErrorLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [EventPipeError] = []

    var handler: @Sendable (EventPipeError) -> Void {
        { [weak self] error in
            guard let self else { return }
            self.lock.lock()
            self.storage.append(error)
            self.lock.unlock()
        }
    }

    var errors: [EventPipeError] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

extension XCTestCase {
    /// Polls until `condition` holds or `timeout` elapses.
    func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: @escaping () async throws -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if try await condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Timed out after \(timeout)s waiting for condition")
    }

    func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("EventPipeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }
}

let testEndpoint = URL(string: "https://example.com/collect")!
