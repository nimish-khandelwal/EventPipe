# EventPipeSample

A minimal host app plus the XCUITest that proves the backgrounding contract:
track three events through the UI, press home, and assert the batch arrives
at a local mock collector.

The Swift sources are checked in; the `.xcodeproj` is not (generated projects
churn badly in git). Recreate it in two minutes:

## Setup

1. In Xcode: **File → New → Project → iOS App**.
   - Product name: `EventPipeSample`
   - Interface: SwiftUI, Language: Swift
   - Check **Include Tests**
   - Save into `Examples/EventPipeSample/`, replacing nothing.
2. Delete the template `EventPipeSampleApp.swift` / `ContentView.swift` and
   drag the checked-in `EventPipeSample/EventPipeSampleApp.swift` into the app
   target; drag `EventPipeSampleUITests/BackgroundFlushUITests.swift` into the
   UI test target (replace the template test files).
3. Add the local package: **File → Add Package Dependencies… → Add Local…**,
   choose the repo root (two directories up), add `EventPipe` to the
   `EventPipeSample` target.
4. In the app target's Info tab, set **App Transport Security Settings →
   Allow Local Networking = YES** (the mock collector is plain HTTP on
   localhost).

## Run

- App: **⌘R** — tap *Track event*, background the app, and watch a flush
  fire (set a breakpoint or point the endpoint at a request bin).
- UI test: **⌘U** — `testBackgroundingFlushesTrackedEvents` runs the whole
  loop against the in-process mock collector.

## What the test asserts

1. With `batchSize` and `flushInterval` set out of reach, tracking 3 events
   sends **nothing**.
2. Pressing home triggers `didEnterBackground` → EventPipe flushes under a
   background task assertion.
3. The collector receives exactly one batch with exactly 3 `button_tap`
   events, in order.
