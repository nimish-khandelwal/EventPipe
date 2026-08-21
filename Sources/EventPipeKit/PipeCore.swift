import Foundation

/// The single place all mutable state lives. Being an actor gives us
/// thread safety without locks: `track()` can be called from any queue and
/// only ever pays the cost of scheduling a message onto this actor.
actor PipeCore {
    private let endpoint: URL
    private let config: EventPipeConfiguration
    private let uploader: EventUploading
    private let store: EventStore?

    /// In-memory queue, mirrored to disk on every change. Head of the array is
    /// the oldest event and always ships first (FIFO).
    private var events: [Event] = []

    /// Failed-attempt count for the current head batch. Resets whenever the
    /// head batch leaves the queue (delivered or dropped).
    private var headBatchAttempts = 0

    /// Single in-flight flush, so concurrent triggers coalesce instead of
    /// racing each other over the same head batch.
    private var flushTask: Task<Void, Never>?

    /// Pending backoff retry; cancelled when an explicit flush arrives.
    private var retryTask: Task<Void, Never>?

    init(
        endpoint: URL,
        config: EventPipeConfiguration,
        uploader: EventUploading
    ) {
        self.endpoint = endpoint
        self.config = config
        self.uploader = uploader

        let directory = config.storageDirectory
            ?? EventStore.defaultDirectory(for: endpoint)
        var loadedStore: EventStore?
        var loadedEvents: [Event] = []
        do {
            let store = try EventStore(directory: directory)
            loadedStore = store
            loadedEvents = try store.load()
        } catch {
            config.onError?(.storageFailed(underlying: error))
        }
        self.store = loadedStore
        self.events = loadedEvents
    }

    // MARK: - Enqueue

    func enqueue(_ event: Event) {
        events.append(event)

        if events.count > config.maxQueuedEvents {
            let overflow = events.count - config.maxQueuedEvents
            events.removeFirst(overflow)
            headBatchAttempts = 0
            config.onError?(.queueOverflowed(droppedCount: overflow))
        }

        persist()

        if events.count >= config.batchSize {
            startFlushIfIdle()
        }
    }

    // MARK: - Flush

    /// Drains the queue batch by batch. Stops (and schedules a backoff retry)
    /// on the first failure so callers are never held for a full retry cycle.
    func flush() async {
        retryTask?.cancel()
        retryTask = nil
        startFlushIfIdle()
        await flushTask?.value
    }

    private func startFlushIfIdle() {
        guard flushTask == nil else { return }
        flushTask = Task { await self.drain() }
    }

    private func drain() async {
        defer { flushTask = nil }

        while !events.isEmpty {
            // max(1, …) so the loop always makes progress even if a caller
            // smuggled in a non-positive batchSize by mutating the struct.
            let batch = Array(events.prefix(max(1, config.batchSize)))

            let body: Data
            do {
                body = try JSONEncoder().encode(BatchPayload(events: batch))
            } catch {
                // An unencodable batch can never succeed; drop it.
                config.onError?(.encodingFailed(underlying: error))
                remove(batch)
                continue
            }

            do {
                try await uploader.upload(body, to: endpoint)
                remove(batch)
            } catch {
                handleUploadFailure(error, batch: batch)
                return
            }
        }
    }

    private func handleUploadFailure(_ error: Error, batch: [Event]) {
        headBatchAttempts += 1
        let pipeError = (error as? EventPipeError)
            ?? .transport(underlying: error)
        config.onError?(pipeError)

        if headBatchAttempts >= config.maxRetryAttempts {
            config.onError?(
                .batchDropped(eventCount: batch.count, attempts: headBatchAttempts)
            )
            remove(batch)
            return
        }

        let delay = min(
            Backoff.delay(
                attempt: headBatchAttempts - 1,
                baseDelay: config.retryBaseDelay,
                maxDelay: config.retryMaxDelay
            ),
            86_400 // hard ceiling so UInt64(seconds * 1e9) can never overflow
        )
        retryTask?.cancel() // an enqueue-triggered drain may race a pending retry
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    /// Removes exactly `batch`'s events, matched by id. Count-based removal
    /// would be wrong here: a queue overflow during the upload's suspension
    /// can evict part of the in-flight batch, and blindly dropping
    /// `batch.count` events from the head would then discard unsent events.
    private func remove(_ batch: [Event]) {
        let ids = Set(batch.map(\.id))
        while let first = events.first, ids.contains(first.id) {
            events.removeFirst()
        }
        headBatchAttempts = 0
        persist()
    }

    private func persist() {
        guard let store else { return }
        do {
            try store.save(events)
        } catch {
            config.onError?(.storageFailed(underlying: error))
        }
    }

    /// Called from `EventPipe.deinit`: stop background retries. Any flush
    /// already in flight completes — the task keeps this actor alive.
    func cancelPendingWork() {
        retryTask?.cancel()
        retryTask = nil
    }

    // MARK: - Test hooks

    var pendingEventCount: Int { events.count }
}

/// Wire format: `{"events": [...]}` so the schema can grow without breaking.
private struct BatchPayload: Encodable {
    let events: [Event]
}
