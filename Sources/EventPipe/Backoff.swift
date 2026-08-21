import Foundation

/// Pure backoff math, kept free of side effects so it is trivially testable.
enum Backoff {
    /// Full-jitter exponential backoff:
    /// `delay = random(0 ... min(maxDelay, baseDelay * 2^attempt))`.
    ///
    /// - Parameters:
    ///   - attempt: Zero-based count of failures so far.
    ///   - random: Injectable RNG in `0...1`; defaults to the system RNG.
    static func delay(
        attempt: Int,
        baseDelay: TimeInterval,
        maxDelay: TimeInterval,
        random: (ClosedRange<Double>) -> Double = { Double.random(in: $0) }
    ) -> TimeInterval {
        let exponent = min(max(attempt, 0), 32) // avoid overflow on pow
        let uncapped = baseDelay * pow(2, Double(exponent))
        // max(0, …) keeps the range valid even for hostile negative inputs —
        // `random(in: 0...(-1))` would trap.
        let capped = max(0, min(maxDelay, uncapped))
        return random(0...capped)
    }
}
