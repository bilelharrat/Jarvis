import Foundation

/// How often each screen's body runs, for the speed tests (2026-11-10, "the input lags"): a
/// keystroke should draw the field, not the session screen and its transcript. Off unless a
/// test turns it on; in a Release build `tick` does nothing at all.
@MainActor
enum BodyCount {
    #if DEBUG
    static var on = false
    private(set) static var counts: [String: Int] = [:]

    static func reset() { counts = [:] }
    static func count(_ name: String) -> Int { counts[name, default: 0] }
    #endif

    /// One run of `name`'s body (`let _ = BodyCount.tick("SessionScreen")` at its top).
    @inline(__always)
    static func tick(_ name: String) {
        #if DEBUG
        if on { counts[name, default: 0] += 1 }
        #endif
    }
}
