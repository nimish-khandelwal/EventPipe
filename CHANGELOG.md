# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org).

## [Unreleased]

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
- SPM and CocoaPods distribution, DocC catalog, CI on two iOS versions.
