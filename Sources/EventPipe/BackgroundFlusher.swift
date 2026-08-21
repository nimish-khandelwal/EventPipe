#if canImport(UIKit) && !os(watchOS)
import UIKit

/// Flushes when the host app enters the background, wrapped in a background
/// task assertion so the OS gives the upload time to finish.
///
/// Uses `NotificationCenter` only — no swizzling, no `UIApplicationDelegate`
/// requirements, nothing the host has to wire up.
final class BackgroundFlusher: @unchecked Sendable {
    private let flush: @Sendable () async -> Void
    private var observer: NSObjectProtocol?

    init(flush: @escaping @Sendable () async -> Void) {
        self.flush = flush
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.flushWithAssertion()
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func flushWithAssertion() {
        let flush = self.flush
        Task {
            // App extensions have no UIApplication.shared; degrade to a plain
            // flush there rather than refusing to work.
            let application = await MainActor.run {
                UIApplication.value(forKey: "sharedApplication") as? UIApplication
            }
            guard let application else {
                await flush()
                return
            }

            let taskID = await MainActor.run {
                application.beginBackgroundTask(withName: "EventPipe.flush")
            }
            await flush()
            if taskID != .invalid {
                await MainActor.run {
                    application.endBackgroundTask(taskID)
                }
            }
        }
    }
}
#endif
