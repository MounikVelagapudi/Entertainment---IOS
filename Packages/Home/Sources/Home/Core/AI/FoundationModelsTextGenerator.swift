// Data side: Apple's on-device model ≈ Android's `FirebaseAiTextGenerator`, but nothing leaves the phone and there's
// no third-party SDK. **Foundation Models** = Apple's built-in LLM framework (iOS 26+, Apple Intelligence devices).
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// ≈ `class FirebaseAiTextGenerator : AiTextGenerator`, backend = ON_DEVICE.
struct FoundationModelsTextGenerator: AiTextGenerator {
    let backend = AiBackend.onDevice

    func generate(_ request: AiRequest) -> AsyncStream<AppResult<String>> {
        AsyncStream { continuation in
            let task = Task {
                // **`#available`** checks the OS version at run time ≈ `if (Build.VERSION.SDK_INT >= ...)`.
                // The package supports iOS 17, but this model needs iOS 26.
                #if canImport(FoundationModels)
                if #available(iOS 26, macOS 26, *) {
                    await Self.stream(request, into: continuation)
                } else {
                    continuation.yield(.error(.ai(.serviceDisabled)))
                }
                #else
                continuation.yield(.error(.ai(.serviceDisabled)))
                #endif
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() } // stop generating if nobody listens
        }
    }

    #if canImport(FoundationModels)
    @available(iOS 26, macOS 26, *)
    private static func stream(_ request: AiRequest, into continuation: AsyncStream<AppResult<String>>.Continuation) async {
        let model = SystemLanguageModel.default
        // Not every device can run it (no Apple Intelligence, still downloading, turned off).
        guard case .available = model.availability else {
            continuation.yield(.error(.ai(.serviceDisabled)))
            return
        }
        // A session is cheap; one per request lets each call have its own instructions ≈ building the model per request.
        let session = LanguageModelSession(model: model, instructions: request.systemInstruction ?? "")
        let options = GenerationOptions(
            samplingMode: .random(top: request.topK),
            temperature: request.temperature,
            maximumResponseTokens: request.maxOutputTokens
        )
        var sent = ""
        do {
            // Each snapshot holds the whole reply so far; send only the new part, so callers get chunks like Firebase's.
            for try await snapshot in session.streamResponse(to: request.prompt, options: options) {
                let text = snapshot.content
                guard text.hasPrefix(sent), text.count > sent.count else { continue }
                continuation.yield(.success(String(text.dropFirst(sent.count))))
                sent = text
            }
        } catch let error as LanguageModelSession.GenerationError {
            continuation.yield(toAiResult(error)) // ≈ `.catch { emit(it.toAiResult()) }`
        } catch is CancellationError {
            // the caller went away; nothing to report
        } catch let error as NSError where error.domain.hasPrefix("FoundationModels") {
            // The model service itself refused (e.g. the iOS Simulator reports the model as available but can't run
            // it: ModelManagerError 1026). That means "not available here", not a one-off failure.
            continuation.yield(.error(.ai(.serviceDisabled)))
        } catch {
            continuation.yield(.failure(.networkFailure(.unknownFailure)))
        }
    }

    /// ≈ `Throwable.toAiResult()`.
    @available(iOS 26, macOS 26, *)
    private static func toAiResult(_ error: LanguageModelSession.GenerationError) -> AppResult<String> {
        switch error {
        case .guardrailViolation, .refusal: .error(.ai(.blocked))
        case .rateLimited, .concurrentRequests: .error(.ai(.quotaExceeded))
        case .assetsUnavailable, .unsupportedLanguageOrLocale: .error(.ai(.serviceDisabled))
        default: .failure(.networkFailure(.unknownFailure))
        }
    }
    #endif
}
