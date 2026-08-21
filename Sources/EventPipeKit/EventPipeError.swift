//
//  EventPipeError.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import Foundation

/// Every failure EventPipe can surface. No `NSError` blobs, no silent drops.
///
/// Delivery is best-effort by design, so `flush()` does not throw. Instead,
/// failures are reported through ``EventPipeConfiguration/onError``.
public enum EventPipeError: Error, Sendable {
    /// The server responded with a non-2xx status code.
    case serverRejected(statusCode: Int)

    /// The request failed before reaching the server (offline, timeout, DNS…).
    case transport(underlying: Error)

    /// Events could not be encoded for upload.
    case encodingFailed(underlying: Error)

    /// Reading or writing the on-disk queue failed.
    case storageFailed(underlying: Error)

    /// A batch exhausted its retry budget and was dropped.
    case batchDropped(eventCount: Int, attempts: Int)

    /// The in-memory queue hit `maxQueuedEvents`; the oldest events were dropped.
    case queueOverflowed(droppedCount: Int)
}

extension EventPipeError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .serverRejected(let statusCode):
            return "EventPipe: server rejected batch with HTTP \(statusCode)"
        case .transport(let underlying):
            return "EventPipe: transport failure – \(underlying)"
        case .encodingFailed(let underlying):
            return "EventPipe: failed to encode events – \(underlying)"
        case .storageFailed(let underlying):
            return "EventPipe: disk queue failure – \(underlying)"
        case .batchDropped(let eventCount, let attempts):
            return "EventPipe: dropped \(eventCount) event(s) after \(attempts) failed attempts"
        case .queueOverflowed(let droppedCount):
            return "EventPipe: queue overflow, dropped \(droppedCount) oldest event(s)"
        }
    }
}
