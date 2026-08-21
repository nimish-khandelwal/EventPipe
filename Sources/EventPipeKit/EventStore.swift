//
//  EventStore.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import CryptoKit
import Foundation

/// On-disk queue of unsent events.
///
/// The whole pending array is rewritten atomically as one JSON file on every
/// change. O(n) per write, which is fine at this scope: the queue is capped at
/// `maxQueuedEvents` and normally holds well under one batch. The payoff is
/// crash safety — the file is always either the old snapshot or the new one,
/// never a torn write.
struct EventStore {
    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        self.fileURL = directory.appendingPathComponent("queue.json")
    }

    /// Default directory for a given endpoint. Hashing the endpoint keeps two
    /// pipes pointed at different backends from sharing a queue.
    static func defaultDirectory(for endpoint: URL) -> URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        let digest = SHA256.hash(data: Data(endpoint.absoluteString.utf8))
        let suffix = digest.map { String(format: "%02x", $0) }.prefix(8).joined()
        return base
            .appendingPathComponent("EventPipe", isDirectory: true)
            .appendingPathComponent(suffix, isDirectory: true)
    }

    func load() throws -> [Event] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode([Event].self, from: data)
    }

    func save(_ events: [Event]) throws {
        if events.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        let data = try encoder.encode(events)
        try data.write(to: fileURL, options: .atomic)
    }
}
