# Getting Started

Integrate EventPipe and send your first event in under five minutes.

## Add the package

In Xcode, choose **File → Add Package Dependencies…** and enter the
repository URL. Or add it to your `Package.swift`:

```swift
.package(url: "https://github.com/YOUR_GITHUB_USERNAME/EventPipe.git", from: "0.1.0")
```

## Create one pipe, keep it alive

Create a single `EventPipe` where your app wires up its services, and hold a
strong reference for the app's lifetime. EventPipe deliberately has no shared
singleton — you own the instance.

In a SwiftUI app, own it at the `App` level and hand it down through the
environment:

```swift
import EventPipe
import SwiftUI

@main
struct MyApp: App {
    // The App struct lives for the process lifetime, so the pipe does too.
    private let analytics = EventPipe(
        endpoint: URL(string: "https://example.com/collect")!,
        configuration: .default
    )

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.analytics, analytics)
        }
    }
}

// One tiny environment key in your app (EventPipe ships no globals):
private struct AnalyticsKey: EnvironmentKey {
    static let defaultValue: EventPipe? = nil
}

extension EnvironmentValues {
    var analytics: EventPipe? {
        get { self[AnalyticsKey.self] }
        set { self[AnalyticsKey.self] = newValue }
    }
}

struct ContentView: View {
    @Environment(\.analytics) private var analytics

    var body: some View {
        Button("Buy") {
            analytics?.track("purchase_tapped")
        }
        .onAppear {
            analytics?.track("screen_view", properties: ["screen": "home"])
        }
    }
}
```

No `ScenePhase` handling is needed: EventPipe listens for the system's
background notification itself and flushes under a background task assertion,
in SwiftUI-lifecycle and UIKit-lifecycle apps alike.

In a UIKit app, the same rule applies — create it in your app/scene delegate
or composition root and keep the reference:

```swift
final class AppServices {
    let analytics = EventPipe(
        endpoint: URL(string: "https://example.com/collect")!,
        configuration: .default
    )
}
```

## Track events

``EventPipe/EventPipe/track(_:properties:)`` is safe from any thread and
returns immediately:

```swift
analytics.track("screen_view", properties: ["screen": "home"])
analytics.track("purchase", properties: [
    "sku": "pro_monthly",
    "price": 9.99,
    "restored": false,
])
```

Property values are ``EventValue``s — strings, integers, doubles, and
booleans, written as plain literals.

## Watch for failures

EventPipe never fails silently. Give it an error handler:

```swift
var config = EventPipeConfiguration.default
config.onError = { error in
    print("analytics: \(error)")
}
```

## Let batching work

Events ship automatically when the batch fills, when the flush interval
elapses, and when the app enters the background. Reach for
``EventPipe/EventPipe/flush()`` only at genuine synchronization points:

```swift
func logout() async {
    analytics.track("logout")
    await analytics.flush()
    // safe to tear down the session now
}
```
