// Domain side of text generation ≈ Android's `core/ai/domain/AiTextGenerator.kt`. Plain Swift, no AI framework.

/// Generates text from a prompt; implementations decide where the model runs ≈ `interface AiTextGenerator`.
protocol AiTextGenerator: Sendable {
    /// Streams the reply as `.success` text chunks in order; a failure ends the stream as one error item
    /// ≈ `fun generate(request): Flow<Result<String, AppError>>`.
    func generate(_ request: AiRequest) -> AsyncStream<AppResult<String>>
    /// Where this generator runs, for the UI's label.
    var backend: AiBackend { get }
}

/// ≈ `data class AiRequest`.
struct AiRequest: Equatable, Sendable {
    let prompt: String
    var systemInstruction: String? = nil
    var temperature = 0.4
    var topK = 40
    var maxOutputTokens = 512
}

/// ≈ `enum class AiBackend { CLOUD, ON_DEVICE }`.
enum AiBackend: Sendable { case cloud, onDevice }
