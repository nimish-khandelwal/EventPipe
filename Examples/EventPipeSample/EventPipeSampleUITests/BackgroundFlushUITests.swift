import Network
import XCTest

/// End-to-end proof of the backgrounding contract: track events in the app,
/// send it to the background, and assert the batch arrives at a local
/// collector — driven purely through the UI like a real host app would be.
final class BackgroundFlushUITests: XCTestCase {
    private var collector: MockCollector!

    override func setUpWithError() throws {
        continueAfterFailure = false
        collector = try MockCollector()
    }

    override func tearDown() {
        collector.stop()
        collector = nil
    }

    func testBackgroundingFlushesTrackedEvents() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-collectorPort", String(collector.port)]
        app.launch()

        let button = app.buttons["trackButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            button.tap()
        }

        // Nothing should have shipped yet: batchSize and flushInterval are
        // set out of reach in the sample app, so only backgrounding flushes.
        XCTAssertEqual(collector.receivedBodies.count, 0)

        XCUIDevice.shared.press(.home)

        let received = expectation(description: "collector receives the batch")
        collector.onRequest = { received.fulfill() }
        wait(for: [received], timeout: 15)

        let body = try XCTUnwrap(collector.receivedBodies.first)
        let payload = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let events = payload?["events"] as? [[String: Any]]
        XCTAssertEqual(events?.count, 3, "all three tracked events flush on background")
        XCTAssertEqual(events?.first?["name"] as? String, "button_tap")
    }
}

/// Minimal HTTP collector on a random localhost port, built on Network.framework.
final class MockCollector {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "mock-collector")
    private let lock = NSLock()
    private var bodies: [Data] = []
    var onRequest: (() -> Void)?

    var receivedBodies: [Data] {
        lock.lock(); defer { lock.unlock() }
        return bodies
    }

    var port: UInt16 { listener.port!.rawValue }

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
        // Wait for the listener to acquire a port.
        let deadline = Date().addingTimeInterval(5)
        while listener.port == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        precondition(listener.port != nil, "collector failed to start")
    }

    func stop() {
        listener.cancel()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveAll(connection, accumulated: Data())
    }

    private func receiveAll(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) {
            [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            var buffer = accumulated
            if let data { buffer.append(data) }

            if let body = Self.extractCompleteBody(from: buffer) {
                self.lock.lock()
                self.bodies.append(body)
                self.lock.unlock()

                let response = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(
                    content: Data(response.utf8),
                    completion: .contentProcessed { _ in connection.cancel() }
                )
                self.onRequest?()
            } else {
                self.receiveAll(connection, accumulated: buffer)
            }
        }
    }

    /// Returns the body once `Content-Length` bytes have arrived after the headers.
    private static func extractCompleteBody(from raw: Data) -> Data? {
        guard let headerEnd = raw.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headers = String(decoding: raw[..<headerEnd.lowerBound], as: UTF8.self)
        let contentLength = headers
            .split(separator: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) }
            ?? 0
        let body = raw[headerEnd.upperBound...]
        guard body.count >= contentLength else { return nil }
        return Data(body.prefix(contentLength))
    }
}
