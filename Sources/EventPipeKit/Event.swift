//
//  Event.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import Foundation

/// A single tracked event. Internal: hosts only ever see `track(_:properties:)`.
struct Event: Codable, Sendable, Equatable {
    let id: UUID
    let name: String
    let properties: [String: EventValue]?
    let timestamp: Date

    init(name: String, properties: [String: EventValue]?, timestamp: Date = Date()) {
        self.id = UUID()
        self.name = name
        self.properties = properties
        self.timestamp = timestamp
    }
}
