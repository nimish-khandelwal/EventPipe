//
//  EventPipeConfiguration.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import Foundation

/// Tuning knobs for an ``EventPipe`` instance.
///
/// Start with ``default`` and override only what you need:
///
/// ```swift
/// var config = EventPipeConfiguration.default
/// config.batchSize = 50
/// config.onError = { error in print(error) }
/// ```
public struct EventPipeConfiguration: Sendable {
    /// Number of buffered events that triggers an automatic flush. Default: 20.
    public var batchSize: Int

    /// Maximum seconds an event waits in memory before a timed flush. Default: 30.
    public var flushInterval: TimeInterval

    /// Attempts per batch before it is dropped. Default: 5.
    public var maxRetryAttempts: Int

    /// Base delay for exponential backoff, in seconds. Default: 1.
    public var retryBaseDelay: TimeInterval

    /// Ceiling for a single backoff delay, in seconds. Default: 60.
    public var retryMaxDelay: TimeInterval

    /// Hard cap on events held (memory + disk). Oldest events are dropped past
    /// this point and reported via ``onError``. Default: 10_000.
    public var maxQueuedEvents: Int

    /// Directory for the on-disk queue. `nil` uses
    /// `Application Support/EventPipe/<endpoint-hash>`, which keeps two pipes
    /// with different endpoints from sharing state. Default: `nil`.
    public var storageDirectory: URL?

    /// Called on an arbitrary queue whenever delivery or storage fails.
    /// EventPipe never fails silently; if you care, listen here. Default: `nil`.
    public var onError: (@Sendable (EventPipeError) -> Void)?

    /// The recommended starting point.
    public static let `default` = EventPipeConfiguration()

    public init(
        batchSize: Int = 20,
        flushInterval: TimeInterval = 30,
        maxRetryAttempts: Int = 5,
        retryBaseDelay: TimeInterval = 1,
        retryMaxDelay: TimeInterval = 60,
        maxQueuedEvents: Int = 10_000,
        storageDirectory: URL? = nil,
        onError: (@Sendable (EventPipeError) -> Void)? = nil
    ) {
        self.batchSize = max(1, batchSize)
        self.flushInterval = max(1, flushInterval)
        self.maxRetryAttempts = max(1, maxRetryAttempts)
        self.retryBaseDelay = max(0.1, retryBaseDelay)
        self.retryMaxDelay = max(retryBaseDelay, retryMaxDelay)
        self.maxQueuedEvents = max(1, maxQueuedEvents)
        self.storageDirectory = storageDirectory
        self.onError = onError
    }

    /// Re-applies the initializer's clamps. The properties are `var` for
    /// ergonomics, so a host can assign invalid values (batchSize = 0,
    /// negative delays) after init; every `EventPipe` normalizes the struct
    /// it receives instead of trusting it.
    func normalized() -> EventPipeConfiguration {
        EventPipeConfiguration(
            batchSize: batchSize,
            flushInterval: flushInterval,
            maxRetryAttempts: maxRetryAttempts,
            retryBaseDelay: retryBaseDelay,
            retryMaxDelay: retryMaxDelay,
            maxQueuedEvents: maxQueuedEvents,
            storageDirectory: storageDirectory,
            onError: onError
        )
    }
}
