//
//  BackoffTests.swift
//  EventPipe
//
//  Created by Nimish Khandelwal.
//

import Foundation
import XCTest
@testable import EventPipeKit

final class BackoffTests: XCTestCase {
    /// With the RNG pinned to the upper bound, delays double per attempt and
    /// stop at the cap.
    func testDelayDoublesAndCaps() {
        let upperBound: (ClosedRange<Double>) -> Double = { $0.upperBound }
        let delays = (0..<8).map {
            Backoff.delay(attempt: $0, baseDelay: 1, maxDelay: 60, random: upperBound)
        }
        XCTAssertEqual(delays, [1, 2, 4, 8, 16, 32, 60, 60])
    }

    func testJitterStaysWithinRange() {
        for attempt in 0..<10 {
            let delay = Backoff.delay(attempt: attempt, baseDelay: 0.5, maxDelay: 30)
            XCTAssertGreaterThanOrEqual(delay, 0)
            XCTAssertLessThanOrEqual(delay, 30)
        }
    }

    func testHugeAttemptCountDoesNotOverflow() {
        let delay = Backoff.delay(attempt: 10_000, baseDelay: 1, maxDelay: 60)
        XCTAssertLessThanOrEqual(delay, 60)
        XCTAssertGreaterThanOrEqual(delay, 0)
        XCTAssertFalse(delay.isNaN)
    }

    func testJitterIsActuallyRandom() {
        let delays = Set((0..<20).map { _ in
            Backoff.delay(attempt: 6, baseDelay: 1, maxDelay: 60)
        })
        XCTAssertGreaterThan(delays.count, 1, "20 samples should not all collide")
    }
}
