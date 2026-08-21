# EventPipeSample

A minimal host app plus the XCUITest that proves the backgrounding contract:
track three events through the UI, press home, and assert the batch arrives
at a local mock collector.

The Swift sources and a `project.yml` are checked in; the `.xcodeproj` is
generated (generated projects churn badly in git).

## Setup

```sh
brew install xcodegen   # once
cd Examples/EventPipeSample
xcodegen generate
```

`project.yml` wires up everything: the app target, the UI test target, the
local `EventPipe` package dependency, and the ATS local-networking exception
the mock collector needs (it speaks plain HTTP on 127.0.0.1).

## Run

- App: open `EventPipeSample.xcodeproj`, **⌘R** — tap *Track event*,
  background the app, and watch a flush fire (set a breakpoint or point the
  endpoint at a request bin).
- UI test: **⌘U** in Xcode, or headless:

  ```sh
  xcodebuild test \
    -project EventPipeSample.xcodeproj \
    -scheme EventPipeSample \
    -destination 'platform=iOS Simulator,name=iPhone 15,OS=17.5'
  ```

## What the test asserts

1. With `batchSize` and `flushInterval` set out of reach, tracking 3 events
   sends **nothing**.
2. Pressing home triggers `didEnterBackground` → EventPipe flushes under a
   background task assertion.
3. The collector receives exactly one batch with exactly 3 `button_tap`
   events, in order.
