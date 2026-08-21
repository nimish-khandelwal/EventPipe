# Performance notes

## Binary size

Measured 2026-08-22, Swift 6.3.3, release configuration, arm64:

```
swift build -c release
xcrun clang -dynamiclib -o libEventPipe.dylib .build/release/EventPipe.build/*.o \
  -framework Foundation -framework CryptoKit \
  -L"$(xcrun --show-sdk-path)/usr/lib/swift" \
  -L"$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/macosx"
strip -x libEventPipe.dylib
du -k libEventPipe.dylib   # → 156 KB
```

**~156 KB** as a stripped dynamic library. Statically linked into a host app
(the SPM default), the linker dead-strips unused code paths, so the real
contribution to a host binary is lower. Zero third-party dependencies; the
only frameworks touched are Foundation, CryptoKit, and (on iOS) UIKit.

Per-object breakdown, release mode, unlinked (upper bound — includes
relocation and symbol overhead the linker removes):

| Object | KB |
| --- | --- |
| PipeCore | 120 |
| EventPipe | 76 |
| EventStore | 68 |
| Event | 52 |
| EventValue | 48 |
| EventPipeConfiguration | 36 |
| EventPipeError | 24 |
| EventUploader | 20 |
| Backoff | 8 |
| BackgroundFlusher | 8 |

## Memory / ARC

Design properties, verified by the test suite and the Thread Sanitizer:

- **No retain cycles by construction.** The three long-lived closures
  (background-flush handler, notification observer, retry task) all capture
  `weak self` or capture only the actor, whose lifetime is intentionally
  extended until in-flight work completes.
- **Deallocation mid-flush is safe** — covered by
  `testDeallocationMidFlushDoesNotCrash`. The flush task retains the internal
  actor until the batch settles; unsent events remain on disk for the next
  instance.
- **Bounded memory.** The queue is hard-capped at
  `maxQueuedEvents` (default 10,000). At the default cap, worst-case resident
  event storage is on the order of a few MB, and overflow evicts oldest-first
  with an `onError` report.
- **`track()` cost at the call site** is constructing one small value and one
  ordered `AsyncStream.yield` — no locks, no disk I/O, no JSON encoding on
  the caller's thread. `testTrackNeverBlocksCaller` asserts 1,000 calls
  complete well under a second (they complete in single-digit milliseconds).

## Instruments checklist

Run the sample app (Examples/) under **Instruments → Leaks + Allocations**:

1. Track 1,000 events, background the app, foreground it, repeat 3×.
2. Leaks: zero expected from EventPipe.
3. Allocations: the `EventPipe`-tagged graph should return to baseline after
   each flush; only the on-disk queue file persists.

Record your results here per release.

## Thread Sanitizer

`swift test --sanitize=thread` runs the full suite — including the 8-queue
concurrent tracking test — and is clean as of 0.1.0. CI enforces this on
every push.
