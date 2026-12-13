import Foundation

/// Something the screen must do ONCE: show a toast, navigate, play a sound...
///
/// Android has two ways to do one-time events:
///   1. `SharedFlow` / `Channel` collected in a `LaunchedEffect` → the event can be LOST if nobody is collecting at
///      that moment (rotation, app in background, screen not yet composed).
///   2. "UI events as state" (Google's current advice): keep the event in the UI state, the screen handles it and then
///      tells the ViewModel "done with id X" ≈ Now in Android's `UserMessage(id)` + `userMessageShown(id)`.
/// We use option 2: the event sits in state until the screen consumes it, so it can never be lost.
///
/// Why the `id`?
///   • Two identical events (the same toast text twice, the same movie picked twice) are still DIFFERENT values, so
///     SwiftUI's `.onChange` / `.task(id:)` fire again. Without it, the second one would be ignored.
///   • "Handled" carries the id, so the ViewModel only clears THAT event, never a newer one that just arrived.
///
/// **Generic `<Value>`** ≈ Kotlin's `data class OneTimeEvent<T>(val id: UUID, val value: T)`.
struct OneTimeEvent<Value: Equatable & Sendable>: Identifiable, Equatable, Sendable {
    let id: UUID
    let value: Value

    /// **Default argument `id: UUID = UUID()`** ≈ `id: UUID = UUID.randomUUID()` in a Kotlin constructor.
    init(_ value: Value, id: UUID = UUID()) {
        self.value = value
        self.id = id
    }
}
