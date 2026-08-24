# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org).

## [Unreleased]

### Changed
- Every Swift source now opens with a standard file header; inline `//`
  comments removed, `///` doc comments kept.

### Fixed
- **Data loss on overflow during upload:** delivered batches are now removed
  from the queue by event id instead of by count. Previously, a queue
  overflow while a batch was in flight could evict part of that batch, and
  count-based removal would then silently discard unsent events.
- **Invalid configuration hardening:** configurations are re-normalized at
  `EventPipe` init, so values assigned after construction (e.g.
  `batchSize = 0`, negative retry delays) can no longer cause an infinite
  drain loop or a `Double.random` trap. `Backoff.delay` also defends itself
  against non-positive inputs, and retry sleeps are capped at 24h to avoid
  nanosecond overflow.
- **Duplicate retries:** a pending backoff retry is now cancelled before a
  new one is scheduled, so an enqueue-triggered flush racing a retry can no
  longer double-schedule and burn through the retry budget early.
- **Background task expiration:** the background flush assertion now has an
  expiration handler that releases it if time runs out, instead of leaving
  the assertion open (watchdog risk). Ending is idempotent.

### Changed
- `flush()` now waits for events already handed to `track()` to cross the
  intake stream, so `track(...); await flush()` deterministically includes
  that event.

## [0.1.0] - 2026-08-22

### Added
- `EventPipe` with the three-symbol public API: `init(endpoint:configuration:)`,
  `track(_:properties:)`, `flush()`.
- In-memory buffering with automatic batch flush on size (`batchSize`) and
  time (`flushInterval`) thresholds.
- Atomic on-disk persistence of unsent events; the queue survives app
  termination and is reloaded on the next launch.
- Full-jitter exponential backoff with retry cap (`maxRetryAttempts`) and
  explicit, reported batch drops.
- Background flush on `didEnterBackground` under a background task assertion
  (iOS; degrades gracefully in app extensions).
- Typed `EventPipeError` covering server rejection, transport, encoding,
  storage, batch drops, and queue overflow — surfaced via
  `EventPipeConfiguration.onError`.
- Queue cap (`maxQueuedEvents`, default 10,000) with oldest-first eviction.
- XCTest suite: batching, FIFO ordering, backoff math, persistence across
  instances, corrupt-file recovery, retry/drop behavior, and concurrent
  `track()` from 8 queues. Clean under the Thread Sanitizer.
- SPM and CocoaPods distribution (module `EventPipeKit`, pod `EventPipe`),
  binary XCFramework, DocC catalog, CI on two iOS versions.
