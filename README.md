# EventPipe

[![CI](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml/badge.svg)](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange)
![iOS 15+](https://img.shields.io/badge/iOS-15%2B-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)

**EventPipe is a small Swift library that gets analytics events from your iOS
app to your server without losing them, without slowing your app down, and
without making you think about it.**

You call `track("something_happened")`. EventPipe takes it from there:
buffers it, writes it to disk, batches it up, sends it, retries if the network
is bad, and flushes before the app goes to sleep. Three public symbols, zero
dependencies, about 156 KB in your binary.

```swift
import EventPipeKit

let pipe = EventPipe(
    endpoint: URL(string: "https://example.com/collect")!,
    configuration: .default
)

pipe.track("screen_view", properties: ["screen": "home"])
```

That's genuinely the whole thing you need to learn. The rest of this README
explains *why* it exists and what it's doing for you underneath.

---

## The problem

Every app wants to know what its users are doing. So you add analytics. And
the first version is always the same: when something happens, fire an HTTP
request.

That works for about a week. Then you notice:

- **You're making hundreds of tiny network calls.** Each tap, each screen
  view, each scroll — a separate request. It drains the battery, hammers your
  backend, and the radio never gets to sleep.
- **Events just vanish.** The user is on the subway, the request fails, and
  that event is gone forever. Your funnel numbers are wrong and you don't
  even know by how much.
- **The app gets killed mid-send.** iOS suspends or terminates your app
  whenever it likes. Whatever was "about to be sent" is lost.
- **Your UI hiccups.** Somebody did the JSON encoding or the disk write on the
  main thread. Now `track()` has a cost, and people start avoiding it, and
  now your data has holes in it.
- **Retries go wrong.** A naive retry loop hammers a struggling server into
  the ground, or retries forever, or gives up too early — and nobody is told.

So you build a queue. Then a persistence layer for the queue. Then batching.
Then retry with backoff. Then background-flush. Then thread safety. And now
you've written an analytics SDK — except it lives in one file in your app,
has no tests, and the person who wrote it left.

The alternative is a big third-party analytics SDK, which solves these
problems but also brings its own dashboard, its own vendor lock-in, swizzled
methods, singletons, and a binary-size bill you didn't ask for.

## The idea

EventPipe sits in the gap between those two options. It's **just the
pipe** — the boring, hard-to-get-right plumbing between `track()` and your
endpoint — and nothing else.

The design rules were:

1. **The caller should never pay for it.** `track()` has to be cheap enough
   that nobody hesitates to call it. Internally, events go through an
   `AsyncStream` into an actor; the call site only does a synchronous, ordered
   `yield` and returns. 1,000 calls take a few milliseconds.
2. **Nothing should be lost, ever.** The pending queue is rewritten
   atomically to disk every time it changes. If the app is killed, the queue
   is reloaded on next launch and delivery resumes. Events leave disk only
   after the server has actually accepted them.
3. **Send in batches, not a firehose.** Events accumulate and ship when a
   batch fills up, when a timer fires, or when the app is backgrounded.
4. **Failures must be loud and bounded.** Retries use full-jitter
   exponential backoff with a cap. After `maxRetryAttempts`, the batch is
   dropped — and that drop is reported to you as a typed error. Nothing fails
   silently.
5. **You own it.** No singletons, no method swizzling, no `+load`, no
   main-thread assumptions, no hidden global state. You create the instance,
   you decide where it lives, you decide when it dies.
6. **It shouldn't care what your server looks like.** EventPipe POSTs a
   plain JSON array of events to a URL you give it. Point it at your own
   backend, a proxy, or anything that accepts JSON.

Everything in the library is a consequence of those six rules.

---

## The SDK

### Installation

**Swift Package Manager**

```swift
dependencies: [
    .package(url: "https://github.com/nimish-khandelwal/EventPipe.git", from: "0.1.0")
]
```

Or in Xcode: **File → Add Package Dependencies…** and paste the repo URL.

**CocoaPods**

```ruby
pod 'EventPipe', '~> 0.1'
```

### The public API

There are exactly three things:

| Symbol | What it does |
| --- | --- |
| `EventPipe(endpoint:configuration:)` | Creates a pipe pointed at your collection URL. Loads any unsent events left over from a previous launch. |
| `track(_ name: String, properties:)` | Records an event. Returns immediately. Safe to call from any thread. |
| `flush() async` | Forces a delivery attempt right now. You almost never need it (see below). |

EventPipe has no UI and no lifecycle hooks beyond "keep the instance alive",
so it works the same in SwiftUI and UIKit apps. A full SwiftUI wiring example
(App-owned instance passed through the environment) is in the DocC Getting
Started article, and there's a SwiftUI sample app in `Examples/`.

### What goes over the wire

Batches are POSTed as JSON:

```json
{
  "events": [
    {
      "id": "…",
      "name": "screen_view",
      "timestamp": "…",
      "properties": { "screen": "home" }
    }
  ]
}
```

Each event gets a UUID `id` that stays the same across retries, so your
backend can deduplicate if a batch ever arrives twice.

### Configuration

Everything tunable lives in `EventPipeConfiguration`. The defaults are
sensible; override only what you need:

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

| Field | Meaning |
| --- | --- |
| `batchSize` | Send when this many events are waiting. |
| `flushInterval` | Send at least this often (seconds), even if the batch isn't full. |
| `maxRetryAttempts` | Give up on a batch after this many consecutive failures. |
| `retryBaseDelay` / `retryMaxDelay` | Bounds for the exponential backoff. |
| `maxQueuedEvents` | Hard cap on the on-disk queue, so it can't grow forever during a long outage. |
| `storageDirectory` | Where the queue lives on disk. Defaults to a directory derived from the endpoint. |
| `onError` | Your hook for every failure. Set this. Seriously. |

### What it guarantees

| Guarantee | How |
| --- | --- |
| `track()` never blocks the caller | Events funnel through an `AsyncStream` into an actor; the call site only pays for an ordered, synchronous `yield`. |
| Nothing is lost across app termination | The pending queue is rewritten atomically to disk on every change and reloaded on the next launch. |
| Delivery failures don't spin | Full-jitter exponential backoff, capped, with a hard drop after `maxRetryAttempts`. Drops are reported, never silent. |
| Backgrounding flushes | On iOS, `didEnterBackground` triggers a flush under a background task assertion (with an expiration handler, so it can't hang the watchdog). |
| Thread-safe | Callable from any queue. The test suite hammers it from 8 queues concurrently and runs clean under the Thread Sanitizer. |
| Host stays in control | No singletons, no swizzling, no `+load`, no main-thread assumptions. You create it, you own its lifetime. |

### When do I call `flush()`?

Mostly never. Batches ship automatically when `batchSize` is reached, every
`flushInterval` seconds, and when the app enters the background. Call it
manually only when you need a synchronization point — right before logout,
for example, or in tests.

`flush()` never throws and never holds you through a retry cycle: it returns
after the queue drains or after the first failure schedules a backoff retry.
It also waits for anything already handed to `track()` to cross the intake
stream, so `track(...); await flush()` reliably includes that event.

### Errors you'll see in `onError`

| Case | What it means |
| --- | --- |
| `serverRejected(statusCode:)` | Endpoint reachable, refused the payload. Check the JSON schema above and your auth. |
| `transport(underlying:)` | Device-side networking failed (offline, ATS, DNS…). Will be retried. |
| `encodingFailed(underlying:)` | An event's properties couldn't be serialized to JSON. |
| `storageFailed(underlying:)` | Reading/writing the on-disk queue failed. |
| `batchDropped(eventCount:attempts:)` | A batch hit `maxRetryAttempts` and was discarded. |
| `queueOverflowed(droppedCount:)` | Queue hit `maxQueuedEvents`; oldest events were evicted. |

### Performance

- **Binary size: ~156 KB** uncompressed arm64, measured by linking the
  release-mode objects into a stripped dynamic library (methodology in
  [PERFORMANCE.md](PERFORMANCE.md)). Static linking into a host app comes in
  lower after dead-strip. Zero dependencies.
- **Leaks:** zero leaks, zero leaked bytes across a 27-lifecycle stress run
  (numbers in [PERFORMANCE.md](PERFORMANCE.md)).
- **`track()` cost:** 1,000 calls complete in a few milliseconds on the
  calling thread (asserted in the test suite, `testTrackNeverBlocksCaller`).

---

## Troubleshooting

Written for the bug report we actually get: *"integration broken, no repro."*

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
