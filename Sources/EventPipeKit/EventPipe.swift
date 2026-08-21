import Foundation
#if canImport(UIKit) && !os(watchOS)
import UIKit
#endif

/// A lightweight analytics event queue.
///
/// The whole public surface is three symbols:
///
/// ```swift
/// let pipe = EventPipe(
///     endpoint: URL(string: "https://example.com/collect")!,
///     configuration: .default
/// )
/// pipe.track("screen_view", properties: ["screen": "home"])
/// await pipe.flush()
/// ```
///
/// ## Guarantees
/// - `track` is safe from any thread and never blocks the caller.
/// - Unsent events are persisted to disk and survive app termination.
/// - Failed batches retry with exponential backoff and jitter, then drop
///   after ``EventPipeConfiguration/maxRetryAttempts``.
/// - On iOS, entering the background triggers a flush under a background
///   task assertion.
/// - No singletons, no swizzling, no main-thread assumptions. You own the
///   instance's lifetime; when it deallocates, in-flight work finishes and
///   anything unsent stays on disk for the next instance.
public final class EventPipe: @unchecked Sendable {
    let core: PipeCore // internal for @testable inspection
    private let timerTask: Task<Void, Never>
    private let intakeTask: Task<Void, Never>
    /// `track()` funnels through this stream: `yield` is synchronous and
    /// order-preserving, so events reach the actor in call order — a bare
    /// `Task { await core.enqueue() }` per event would not guarantee FIFO.
    private let intake: AsyncStream<Event>.Continuation
    /// Intake barrier: `flush()` waits until every event tracked before the
    /// call has crossed the stream into the actor, so `track(); await flush()`
    /// reliably includes that event.
    private let tracked = IntakeCounter()
    private let processed = IntakeCounter()
    #if canImport(UIKit) && !os(watchOS)
    private let backgroundFlusher: BackgroundFlusher
    #endif

    /// Creates an independent pipe. Two instances with the same endpoint share
    /// a disk queue; creating the SDK twice is safe.
    ///
    /// - Parameters:
    ///   - endpoint: URL that receives `POST` batches as `{"events": [...]}`.
    ///   - configuration: Tuning knobs; start with `.default`.
    public convenience init(
        endpoint: URL,
        configuration: EventPipeConfiguration = .default
    ) {
        self.init(
            endpoint: endpoint,
            configuration: configuration,
            uploader: URLSessionUploader()
        )
    }

    /// Internal seam for tests: inject a fake uploader.
    init(
        endpoint: URL,
        configuration: EventPipeConfiguration,
        uploader: EventUploading
    ) {
        // Properties on the struct are `var`; a host may have assigned values
        // the initializer's clamps never saw. Normalize before trusting them.
        let configuration = configuration.normalized()
        let core = PipeCore(
            endpoint: endpoint,
            config: configuration,
            uploader: uploader
        )
        self.core = core

        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        self.intake = continuation
        let processed = self.processed
        self.intakeTask = Task {
            for await event in stream {
                await core.enqueue(event)
                processed.increment()
            }
        }

        let interval = configuration.flushInterval
        self.timerTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: UInt64(interval * 1_000_000_000)
                )
                guard !Task.isCancelled else { return }
                await core.flush()
            }
        }

        #if canImport(UIKit) && !os(watchOS)
        self.backgroundFlusher = BackgroundFlusher { await core.flush() }
        #endif
    }

    deinit {
        timerTask.cancel()
        intake.finish() // lets the intake task drain what was yielded, then end
        let core = self.core
        Task { await core.cancelPendingWork() }
    }

    /// Records an event. Safe to call from any thread; returns immediately.
    ///
    /// - Parameters:
    ///   - name: Event name, e.g. `"screen_view"`.
    ///   - properties: Optional JSON-safe payload. Literals work:
    ///     `["screen": "home", "count": 3]`.
    public func track(
        _ name: String,
        properties: [String: EventValue]? = nil
    ) {
        tracked.increment()
        intake.yield(Event(name: name, properties: properties))
    }

    /// Sends everything currently queued, oldest first. Returns when the queue
    /// is drained or the first delivery failure schedules a backoff retry —
    /// it never holds the caller through a retry cycle, and it never throws;
    /// failures are reported via ``EventPipeConfiguration/onError``.
    public func flush() async {
        // Wait for events already handed to `track()` to cross the intake
        // stream, so they are part of this flush.
        let target = tracked.current
        while processed.current < target {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        await core.flush()
    }
}

/// Minimal lock-guarded counter; avoids pulling in an atomics dependency.
final class IntakeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }

    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
