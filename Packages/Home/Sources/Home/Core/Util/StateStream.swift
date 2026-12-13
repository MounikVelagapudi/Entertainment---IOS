// Copied from the POS package (same helper). When a third tab needs it, move it to a shared Core package.
import os

/// A value that can be read now and watched for changes ≈ Kotlin's **`MutableStateFlow`**.
///
/// - `value` ≈ `stateFlow.value`
/// - `stream()` ≈ `collect { }`: an **`AsyncStream`** that first gives the current value, then every change.
///   Only the newest value is kept for slow readers ≈ `conflate()`.
///
/// Swift has no built-in StateFlow, so this small helper plays that role everywhere in the POS module.
/// `final class ...: Sendable` + a lock = safe to use from any thread.
final class StateStream<Value: Sendable>: Sendable {

    private struct State {
        var value: Value
        var continuations: [UInt64: AsyncStream<Value>.Continuation] = [:]
        var nextId: UInt64 = 0
    }

    private let state: OSAllocatedUnfairLock<State>

    init(_ initial: Value) {
        state = OSAllocatedUnfairLock(initialState: State(value: initial))
    }

    /// The current value ≈ `stateFlow.value`.
    var value: Value { state.withLock { $0.value } }

    /// Replaces the value and tells every watcher ≈ `mutableStateFlow.value = newValue`.
    func set(_ newValue: Value) {
        update { $0 = newValue }
    }

    /// Changes the value in place, atomically ≈ `mutableStateFlow.update { }`.
    /// `(inout Value) -> Void`: the closure may change the value it's given.
    func update(_ change: (inout Value) -> Void) {
        // `withLockUnchecked`: the closure runs right here while locked, so it needn't be `@Sendable`.
        let (value, continuations) = state.withLockUnchecked { state -> (Value, [AsyncStream<Value>.Continuation]) in
            change(&state.value)
            return (state.value, Array(state.continuations.values))
        }
        for continuation in continuations { continuation.yield(value) } // ≈ emit to every collector
    }

    /// A new stream of values for one watcher ≈ calling `collect` on a StateFlow.
    /// The stream ends when the watching task is cancelled (≈ the collecting coroutine is cancelled).
    func stream() -> AsyncStream<Value> {
        // **`AsyncStream.makeStream`** gives a stream + its `continuation` (the "emitter") ≈ a `Channel` / `callbackFlow`.
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = state.withLock { state -> UInt64 in
            let id = state.nextId
            state.nextId += 1
            state.continuations[id] = continuation
            return id
        }
        continuation.yield(value)
        // **`onTermination`** runs when the reader stops ≈ `awaitClose { }` in a callbackFlow.
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.continuations.removeValue(forKey: id) }
        }
        return stream
    }
}

extension AsyncSequence where Element: Sendable {
    /// The first value ≈ Kotlin's `flow.first()`.
    func firstValue() async -> Element? {
        // `try?` turns a thrown error into `nil` ≈ `runCatching { }.getOrNull()`.
        try? await first(where: { _ in true })
    }
}

extension StateStream {
    /// A stream of `transform(value)`, skipping repeats ≈ `stateFlow.map { }.distinctUntilChanged()`.
    func stream<T: Sendable & Equatable>(_ transform: @escaping @Sendable (Value) -> T) -> AsyncStream<T> {
        let source = stream()
        return AsyncStream { continuation in
            let task = Task {
                var last: T?
                for await value in source {
                    let mapped = transform(value)
                    if mapped != last {
                        last = mapped
                        continuation.yield(mapped)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension AsyncStream where Element: Sendable {
    /// Transforms every value ≈ `flow.map { }`. Returns an `AsyncStream` again so protocol signatures stay simple.
    func mapStream<T: Sendable>(_ transform: @escaping @Sendable (Element) -> T) -> AsyncStream<T> {
        let source = self
        return AsyncStream<T> { continuation in
            let task = Task {
                for await value in source { continuation.yield(transform(value)) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension Resource {
    /// Maps the success value, keeps loading/error ≈ the `when (resource)` blocks in every Android repo.
    func map<R: Sendable>(_ transform: (T) -> R) -> Resource<R> {
        switch self {
        case .loading: .loading
        case .success(let data): .success(transform(data))
        case .error(let message): .error(message)
        }
    }
}
