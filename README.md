# EventPipe

[![CI](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml/badge.svg)](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange)
![iOS 15+](https://img.shields.io/badge/iOS-15%2B-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)

**A tiny Swift library that sends analytics events from your iOS app to your
server — reliably, in batches, without slowing your app down.**

```swift
import EventPipeKit

let pipe = EventPipe(
    endpoint: URL(string: "https://example.com/collect")!,
    configuration: .default
)

pipe.track("screen_view", properties: ["screen": "home"])
```

That's the whole API: `init`, `track`, `flush`. Zero dependencies, ~156 KB.

## The problem

The first version of analytics in every app is: *something happens → fire an
HTTP request*. It breaks fast:

- Hundreds of tiny requests drain the battery and hammer your backend.
- User loses signal → the request fails → the event is gone forever.
- iOS kills the app mid-send → whatever was "about to go" is lost.
- Someone does JSON encoding on the main thread → the UI stutters.
- Retries either spam a struggling server or give up silently.

So you end up writing a queue, then disk persistence, then batching, then
backoff, then background flushing, then thread safety… and now you've built
an analytics SDK inside your app, with no tests. The alternative is a big
vendor SDK with its own dashboard, lock-in, and swizzling.

## The idea

EventPipe is **just the pipe** between `track()` and your endpoint. Nothing
else. It follows a few simple rules:

1. **`track()` is free.** It returns immediately; the work happens on an actor
   in the background.
2. **Nothing is lost.** Unsent events are written to disk atomically and
   reloaded on next launch. They leave disk only after the server says OK.
3. **Send in batches.** When the batch fills up, on a timer, or when the app
   goes to the background.
4. **Fail loudly, not forever.** Exponential backoff with jitter; after
   `maxRetryAttempts` the batch is dropped *and you're told about it*.
5. **You own it.** No singletons, no swizzling, no global state. You make the
   instance, you keep it alive.
6. **Any server works.** It just POSTs JSON to a URL you give it.

## Install

**Swift Package Manager**

```swift
.package(url: "https://github.com/nimish-khandelwal/EventPipe.git", from: "0.1.0")
```

**CocoaPods**

```ruby
pod 'EventPipe', '~> 0.1'
```

## Using it

```swift
// 1. Create one instance and keep it alive (e.g. in your App / AppDelegate).
let pipe = EventPipe(endpoint: collectURL, configuration: .default)

// 2. Track from anywhere, any thread.
pipe.track("purchase", properties: ["sku": "abc", "price": 9.99])

// 3. Optional: force a send (before logout, in tests). Usually not needed.
await pipe.flush()
```

Events are POSTed as:

```json
{ "events": [ { "id": "…", "name": "purchase", "timestamp": "…", "properties": { … } } ] }
```

`id` is a UUID that stays the same across retries — dedupe on it server-side.

## Configuration

```swift
var config = EventPipeConfiguration.default
config.batchSize = 50          // send when this many are queued (default 20)
config.flushInterval = 60      // or at least every N seconds (default 30)
config.maxRetryAttempts = 3    // give up on a batch after N failures (default 5)
config.onError = { error in    // every failure lands here — set this!
    print(error)
}
let pipe = EventPipe(endpoint: collectURL, configuration: config)
```

Also available: `retryBaseDelay`, `retryMaxDelay`, `maxQueuedEvents`
(disk cap), `storageDirectory`.

Errors you can get in `onError`: `serverRejected`, `transport`,
`encodingFailed`, `storageFailed`, `batchDropped`, `queueOverflowed`.

## Quick troubleshooting

- **Nothing arrives?** Set `onError` first. If it's silent, you're probably
  still buffering — wait past `flushInterval` or call `flush()`.
- **`serverRejected`** → your endpoint refused the JSON. Check schema / auth
  (EventPipe sends no auth headers; use the URL or a proxy).
- **`transport`** → network / ATS. Endpoint must be HTTPS.
- **Duplicates after a crash?** Expected; dedupe on event `id`.
- **`batchDropped`** → server failed `maxRetryAttempts` times. Raise it if
  your backend has long outages.

## More

- Performance numbers & methodology: [PERFORMANCE.md](PERFORMANCE.md)
- Supported OS versions: [COMPATIBILITY.md](COMPATIBILITY.md)
- Full docs: **Product → Build Documentation** in Xcode, or
  `swift package generate-documentation`
- Sample SwiftUI app: `Examples/`

## License

MIT. See [LICENSE](LICENSE).
