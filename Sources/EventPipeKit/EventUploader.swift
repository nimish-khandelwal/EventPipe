//
//  EventUploader.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Abstraction over the network so tests can inject failures deterministically.
protocol EventUploading: Sendable {
    /// Delivers one encoded batch. Throws `EventPipeError` on failure.
    func upload(_ body: Data, to endpoint: URL) async throws
}

/// Production uploader: one `POST` per batch, JSON body.
struct URLSessionUploader: EventUploading {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func upload(_ body: Data, to endpoint: URL) async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request)
        } catch {
            throw EventPipeError.transport(underlying: error)
        }

        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            throw EventPipeError.serverRejected(statusCode: http.statusCode)
        }
    }
}
