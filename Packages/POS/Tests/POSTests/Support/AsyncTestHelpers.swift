// SUPPORT › Async helpers ≈ `advanceUntilIdle()` / Turbine's `awaitItem()` for code that updates state later.

import Foundation
import Testing
@testable import POS

/// Waits until `condition` is true (or fails after ~2 s) ≈ `advanceUntilIdle()` / Turbine's `awaitItem()`
/// for code that updates state from background streams.
@MainActor
func eventually(_ message: Comment = "condition never became true", _ condition: @MainActor () async -> Bool) async {
    for _ in 0..<200 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record(message)
}
