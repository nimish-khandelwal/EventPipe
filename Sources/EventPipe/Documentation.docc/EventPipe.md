# ``EventPipe``

A lightweight analytics event queue for iOS with a three-symbol API.

## Overview

EventPipe buffers events in memory, flushes them in batches on size or time
thresholds, persists unsent events to disk so nothing is lost across app
termination, and retries failed deliveries with exponential backoff.

```swift
let pipe = EventPipe(
    endpoint: URL(string: "https://example.com/collect")!,
    configuration: .default
)
pipe.track("screen_view", properties: ["screen": "home"])
```

It is designed to be embedded in apps its authors don't control: no
singletons, no swizzling, no main-thread assumptions, and a typed error
channel so nothing ever fails silently.

## Topics

### Essentials

- <doc:GettingStarted>
- ``EventPipe/EventPipe``

### Configuration

- ``EventPipeConfiguration``
- ``EventValue``

### Error handling

- ``EventPipeError``
