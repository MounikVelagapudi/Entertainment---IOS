// SUPPORT › Helpers for async code ≈ Turbine's `test { awaitItem() }` and `advanceUntilIdle()`.
// `firstMatch` waits for the first stream value matching a condition (with a 2 s timeout).
// `eventually` polls a condition on the main thread until it's true (2 s max).

import Foundation
import Testing
@testable import Home

/// Reads a stream until a value matches (or fails after ~2 s) ≈ Turbine's `awaitItem()` until a condition.
func firstMatch<T: Sendable>(_ stream: AsyncStream<T>, _ predicate: @escaping @Sendable (T) -> Bool) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { for await value in stream where predicate(value) { return value }; return nil }
        group.addTask { try? await Task.sleep(for: .seconds(2)); return nil }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

@MainActor
func eventually(_ message: Comment = "condition never became true", _ condition: @MainActor () -> Bool) async {
    for _ in 0..<200 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record(message)
}
