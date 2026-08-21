# EventPipe

[![CI](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml/badge.svg)](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange)
![iOS 15+](https://img.shields.io/badge/iOS-15%2B-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)

A lightweight analytics event queue for iOS. Buffers events in memory, flushes
in batches, persists unsent events to disk, and retries with exponential
backoff — all behind a three-symbol API.

```swift
import EventPipeKit

let pipe = EventPipe(
    endpoint: URL(string: "https://example.com/collect")!,
    configuration: .default
)

pipe.track("screen_view", properties: ["screen": "home"])

await pipe.flush() // usually unnecessary; see below
```

That is the entire public surface: `init`, `track`, `flush`.

Works identically in SwiftUI-lifecycle and UIKit-lifecycle apps — EventPipe
has no UI and no lifecycle requirements beyond "keep the instance alive".
A full SwiftUI wiring example (App-owned instance passed via the
environment) is in the DocC Getting Started article; the sample app in
`Examples/` is SwiftUI.

## Installation

### Swift Package Manager

```swift
dependencies: [
    .package(url: "https://github.com/nimish-khandelwal/EventPipe.git", from: "0.1.0")
]
```

Or in Xcode: **File → Add Package Dependencies…** and paste the repo URL.

### CocoaPods

```ruby
pod 'EventPipe', '~> 0.1'
```

## What it guarantees

| Guarantee | How |
| --- | --- |
| `track()` never blocks the caller | Events funnel through an `AsyncStream` into an actor; the call site only pays for an ordered, synchronous `yield`. |
| Nothing is lost across app termination | The pending queue is rewritten atomically to disk on every change and reloaded on the next launch. |
| Delivery failures don't spin | Full-jitter exponential backoff, capped, with a hard drop after `maxRetryAttempts`. Drops are reported, never silent. |
| Backgrounding flushes | On iOS, `didEnterBackground` triggers a flush under a background task assertion. |
| Thread-safe | Callable from any queue. The test suite hammers it from 8 queues concurrently and runs clean under the Thread Sanitizer. |
| Host stays in control | No singletons, no swizzling, no `+load`, no main-thread assumptions. You create it, you own its lifetime. |

## Configuration

Everything tunable lives in `EventPipeConfiguration`:

```swift
var config = EventPipeConfiguration.default
config.batchSize = 50          // default 20
config.flushInterval = 60      // seconds, default 30
config.maxRetryAttempts = 3    // default 5
config.onError = { error in
    // EventPipe never fails silently. Every delivery/storage failure and
    // every dropped batch lands here as a typed `EventPipeError`.
    logger.warning("\(error)")
}

let pipe = EventPipe(endpoint: endpoint, configuration: config)
```

Events are POSTed as JSON:

```json
{ "events": [ { "id": "…", "name": "screen_view", "timestamp": "…", "properties": { "screen": "home" } } ] }
```

## When do I call `flush()`?

Mostly never. Batches ship automatically when `batchSize` is reached, every
`flushInterval` seconds, and when the app enters the background. Call it
manually only when you need a synchronization point — e.g. right before
logout, or in tests.

`flush()` never throws and never holds you through a retry cycle: it returns
after the queue drains or after the first failure schedules a backoff retry.

## Performance

- **Binary size contribution: ~156 KB** uncompressed arm64, measured by
  linking the release-mode objects into a stripped dynamic library
  (methodology in [PERFORMANCE.md](PERFORMANCE.md)). Static linking into a
  host app comes in lower after dead-strip. EventPipe has zero dependencies.
- **Leaks:** zero leaks, zero leaked bytes across a 27-lifecycle stress run
  (methodology and numbers in [PERFORMANCE.md](PERFORMANCE.md)).
- 1,000 `track()` calls complete in a few milliseconds on the calling thread
  (asserted in the test suite, `testTrackNeverBlocksCaller`).

## Troubleshooting

Written for the report we actually get: *"integration broken, no repro."*

**No events arriving at my endpoint.**
1. Set `config.onError` first — EventPipe reports every failure there. An
   integration without an error handler is flying blind.
2. `serverRejected(statusCode:)` in the log → your endpoint is reachable but
   refusing the payload. Check the JSON schema above and your auth layer
   (EventPipe sends no auth headers; put tokens in the URL or a proxy).
3. `transport(underlying:)` → device-side networking. Check ATS: your endpoint
   must be HTTPS or carry an ATS exception.
4. Nothing in the log at all → events are still buffering. Have you waited
   past `flushInterval`, or tracked fewer than `batchSize` events with no
   manual `flush()`?

**Events arrive, but late.** That's the buffer working as designed. Lower
`batchSize` / `flushInterval`, or call `flush()` at your critical moments.

**Duplicate events after a crash.** EventPipe removes events from disk only
after the server accepts the batch. A crash between server accept and disk
update re-sends that batch on next launch — dedupe server-side on the event
`id` (a UUID, stable across retries).

**`batchDropped` in the error log.** The endpoint failed `maxRetryAttempts`
times in a row. The events are gone by design — raise `maxRetryAttempts` if
your backend has long outages, but the queue cap (`maxQueuedEvents`) is the
real protection against unbounded disk growth.

**Two SDK instances fighting.** Two `EventPipe`s with the same endpoint share
a disk directory by default (each loads the queue at its own init). That is
safe but can double-send after a relaunch race; give each instance its own
`storageDirectory` if you truly need two pipes to one endpoint.

## Compatibility

Deployment target iOS 15, forward-built with the current SDK. Support window
and deprecation policy: [COMPATIBILITY.md](COMPATIBILITY.md).

## Documentation

Full DocC catalog: build **Product → Build Documentation** in Xcode, or
`swift package generate-documentation`.

## License

MIT. See [LICENSE](LICENSE).
