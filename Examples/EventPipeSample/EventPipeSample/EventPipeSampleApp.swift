//
//  EventPipeSampleApp.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import EventPipeKit
import SwiftUI

@main
struct EventPipeSampleApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

/// One pipe for the app's lifetime, pointed at a local mock collector.
/// The UI test launches the app with `-collectorPort <port>` and runs a tiny
/// HTTP server on that port to observe the background flush.
@MainActor
final class AnalyticsModel: ObservableObject {
    @Published var trackedCount = 0
    @Published var lastError = "none"

    let pipe: EventPipe

    init() {
        let port = UserDefaults.standard.string(forKey: "collectorPort") ?? "9876"
        var config = EventPipeConfiguration.default
        config.batchSize = 1_000
        config.flushInterval = 600
        let errorBox = ErrorBox()
        config.onError = { error in
            Task { @MainActor in errorBox.owner?.lastError = "\(error)" }
        }
        pipe = EventPipe(
            endpoint: URL(string: "http://127.0.0.1:\(port)/collect")!,
            configuration: config
        )
        errorBox.owner = self
    }

    func track() {
        trackedCount += 1
        pipe.track("button_tap", properties: ["count": .int(trackedCount)])
    }
}

/// Breaks the init-order cycle between the model and its onError closure.
final class ErrorBox: @unchecked Sendable {
    weak var owner: AnalyticsModel?
}

struct ContentView: View {
    @StateObject private var model = AnalyticsModel()

    var body: some View {
        VStack(spacing: 16) {
            Text("EventPipe Sample")
                .font(.title)
            Text("Tracked: \(model.trackedCount)")
                .accessibilityIdentifier("trackedCountLabel")
            Button("Track event") {
                model.track()
            }
            .accessibilityIdentifier("trackButton")
            Text("Last error: \(model.lastError)")
                .font(.footnote)
                .accessibilityIdentifier("lastErrorLabel")
        }
        .padding()
    }
}
