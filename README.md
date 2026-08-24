# EventPipe

[![CI](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml/badge.svg)](https://github.com/nimish-khandelwal/EventPipe/actions/workflows/ci.yml)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange)
![iOS 15+](https://img.shields.io/badge/iOS-15%2B-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)

A small Swift library that gets analytics events from your iOS app to your
server without losing them. You call `track`, it takes care of batching,
retries, disk persistence and background flushing.

```swift
import EventPipeKit

let pipe = EventPipe(
    endpoint: URL(string: "https://example.com/collect")!,
    configuration: .default
)

pipe.track("screen_view", properties: ["screen": "home"])
```

That is the whole API: `init`, `track`, `flush`. No dependencies, no
dashboard, no account. It posts JSON to a URL you own.

## Why I built it

The first version of analytics in every app is the same: something happens,
fire an HTTP request. I have watched that break in all the usual ways. The
user loses signal and the event is gone. iOS kills the app mid-send. Someone
encodes JSON on the main thread and the UI stutters. Retries hammer a
struggling backend, or give up without telling anyone. So you start adding a
queue, then disk persistence, then batching, then backoff... and now there is
an untested analytics SDK living inside your app. The alternative is a big
vendor SDK with its own dashboard, lock-in and swizzling.

EventPipe is only the part between `track()` and your endpoint, with the
rules written down and tested:

- `track()` is free. It returns immediately; everything happens on an actor
  in the background.
- Nothing is lost. Unsent events are written to disk atomically and reloaded
  on the next launch. They leave disk only after your server says OK.
- Events ship in batches: when the batch fills, on a timer, and when the app
  goes to the background (under a background task assertion, so iOS gives
  the upload time to finish).
- Failures retry with exponential backoff and jitter. After
  `maxRetryAttempts` the batch is dropped and you are told about it through
  `onError`. Nothing fails silently.
- You own the instance. No singletons, no swizzling, no global state.

## Install

Swift Package Manager:

```swift
.package(url: "https://github.com/nimish-khandelwal/EventPipe.git", from: "0.1.0")
```

CocoaPods:

```ruby
pod 'EventPipe', '~> 0.1'
```

## Using it

Create one pipe and keep it alive, for example in your `App` struct or app
delegate:

```swift
let pipe = EventPipe(endpoint: collectURL, configuration: .default)
```

Track from anywhere, any thread. Property values can be strings, numbers or
bools, written as literals:

```swift
pipe.track("purchase", properties: ["sku": "abc", "price": 9.99])
```

Force a send when you need one, for example before logout or in tests.
Normally you never call this; the timer and the background flush cover it:

```swift
await pipe.flush()
```

Your server receives a POST like this:

```json
{ "events": [ { "id": "…", "name": "purchase", "timestamp": "…", "properties": { … } } ] }
```

The `id` is a UUID that stays the same across retries, so deduplicate on it
server-side and crash-related duplicates disappear.

## Configuration

```swift
var config = EventPipeConfiguration.default
config.batchSize = 50          // send when this many are queued (default 20)
config.flushInterval = 60      // or at least every N seconds (default 30)
config.maxRetryAttempts = 3    // drop a batch after N failures (default 5)
config.onError = { error in    // every failure lands here — please set this
    print(error)
}
let pipe = EventPipe(endpoint: collectURL, configuration: config)
```

Also available: `retryBaseDelay`, `retryMaxDelay`, `maxQueuedEvents` (the
disk cap) and `storageDirectory`.

`onError` can report: `serverRejected`, `transport`, `encodingFailed`,
`storageFailed`, `batchDropped`, `queueOverflowed`.

## If something looks wrong

- **Nothing arrives at the server.** Set `onError` first. If it stays
  silent, the events are probably still buffering; wait past
  `flushInterval` or call `flush()`.
- **`serverRejected`.** Your endpoint refused the JSON. Check the schema and
  auth. EventPipe sends no auth headers; put a token in the URL or behind a
  proxy.
- **`transport`.** Network or ATS. The endpoint needs to be HTTPS.
- **Duplicates after a crash.** Expected, by design. Dedupe on the event
  `id`.
- **`batchDropped`.** The server failed `maxRetryAttempts` times in a row.
  Raise the limit if your backend has long outages.

## More

- Binary size and leak measurements, with methodology: [PERFORMANCE.md](PERFORMANCE.md)
- Supported OS versions and deprecation policy: [COMPATIBILITY.md](COMPATIBILITY.md)
- Full docs: *Product → Build Documentation* in Xcode, or
  `swift package generate-documentation`
- Sample SwiftUI app with a UI test of the background flush: `Examples/`

## License

MIT. See [LICENSE](LICENSE).
