import SwiftUI

/// Card at the top of the reviews: what viewers said, streamed in as the model writes ≈ `@Composable fun AiTakeCard`.
struct AiTakeCard: View {
    let state: AiTakeUiState
    let onGenerateClick: @MainActor () -> Void

    var body: some View {
        if state != .hidden {
            VStack(alignment: .leading, spacing: 10) {
                header
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16)) // ≈ secondaryContainer
            .animation(.default, value: state) // ≈ Modifier.animateContentSize()
        }
    }

    private var header: some View {
        HStack {
            Text("AI Take").font(.headline)
            Spacer()
            if let backend {
                Text(backend == .cloud ? "Cloud" : "On-device")
                    .font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay(Capsule().stroke(.secondary)) // ≈ a disabled AssistChip
            }
        }
    }

    /// **`@ViewBuilder`** lets a property return different views per case ≈ a `when` inside a composable.
    @ViewBuilder
    private var content: some View {
        switch state {
        case .hidden:
            EmptyView()
        case .notEnoughReviews:
            Text("Not enough reviews yet for an AI Take.").font(.callout)
        case .idle(let reviewCount):
            Text("Summarize what \(reviewCount) viewers said. Spoilers left out.").font(.callout)
            Button(action: onGenerateClick) { Text("Summarize reviews").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
        case .streaming(let take):
            if let take, !take.summary.trimmingCharacters(in: .whitespaces).isEmpty {
                TakeBody(take: take)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading reviews…").font(.callout)
                }
            }
        case .done(let take):
            TakeBody(take: take)
            HStack {
                Text("Based on \(take.usedReviews) of \(take.totalReviews) reviews · AI can be wrong").font(.caption2)
                Spacer()
                Button("Regenerate", action: onGenerateClick)
            }
        case .error(let message):
            Text(message).font(.callout)
            Button("Try again", action: onGenerateClick).buttonStyle(.bordered)
        }
    }

    private var backend: AiBackend? {
        switch state {
        case .streaming(let take): take?.backend
        case .done(let take): take.backend
        default: nil
        }
    }
}

private struct TakeBody: View {
    let take: AiTake

    var body: some View {
        Text(take.summary).font(.body)
        if let loved = take.loved { labelled("Viewers loved", loved) }
        if let disliked = take.disliked { labelled("Viewers disliked", disliked) }
    }

    /// Bold label + plain text ≈ `buildAnnotatedString { withStyle(bold) { ... } }`.
    /// Two `Text`s joined with `+` keep their own styles.
    private func labelled(_ label: String, _ text: String) -> some View {
        (Text("\(label): ").fontWeight(.semibold) + Text(text)).font(.callout)
    }
}

private let previewTake = AiTake(
    summary: "A tense, patient thriller most viewers found gripping. The lead performance gets the most praise.",
    loved: "slow-burn tension, lead performance, score", disliked: "rushed final act",
    usedReviews: 6, totalReviews: 8, backend: .onDevice
)

#Preview("Idle") { AiTakeCard(state: .idle(reviewCount: 8), onGenerateClick: {}).padding() }
#Preview("Done") { AiTakeCard(state: .done(previewTake), onGenerateClick: {}).padding() }
#Preview("Error") { AiTakeCard(state: .error(aiTakeErrorMessage), onGenerateClick: {}).padding() }
