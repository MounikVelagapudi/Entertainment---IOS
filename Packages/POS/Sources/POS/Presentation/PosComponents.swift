import SwiftUI

/// A small coloured label with the sync status ≈ Android's `@Composable fun StatusChip(status)`.
/// A SwiftUI **`View`** struct ≈ a `@Composable` function; `body` ≈ the function's content.
struct StatusChip: View {
    let status: SyncStatus

    var body: some View {
        Text(status.displayName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: RoundedRectangle(cornerRadius: 6)) // ≈ Modifier.background(color, shape)
    }

    /// Same colour groups as Material's primary / tertiary / error / surfaceVariant containers.
    private var background: Color {
        switch status {
        case .synced: .blue.opacity(0.15)
        case .pending: .purple.opacity(0.15)
        case .conflict, .failed, .awaitingPayment: .red.opacity(0.15)
        case .voided, .shipToHome: .gray.opacity(0.15)
        }
    }

    private var foreground: Color {
        switch status {
        case .synced: .blue
        case .pending: .purple
        case .conflict, .failed, .awaitingPayment: .red
        case .voided, .shipToHome: .secondary
        }
    }
}

/// Green/red dot + "Online"/"Offline" ≈ `OnlineIndicator(isOnline)`.
struct OnlineIndicator: View {
    let isOnline: Bool

    var body: some View {
        HStack(spacing: 6) { // ≈ Row(horizontalArrangement = spacedBy(6.dp))
            Circle()
                .fill(isOnline ? Color(red: 0.18, green: 0.49, blue: 0.20) : Color(red: 0.78, green: 0.16, blue: 0.16))
                .frame(width: 8, height: 8)
            Text(isOnline ? "Online" : "Offline").font(.caption)
        }
        .accessibilityElement(children: .combine) // one VoiceOver stop ≈ Modifier.semantics(mergeDescendants = true)
    }
}

/// A full-width "‹ Back" text button like Android's TextButton(onClick = onBack).
struct BackTextButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action).font(.subheadline)
    }
}

extension Int64 {
    /// "14:03:59" ≈ Android's `fun Long.formatTime()` with `SimpleDateFormat("HH:mm:ss", Locale.US)`.
    func formatTime() -> String {
        Date(timeIntervalSince1970: Double(self) / 1000).formatted(
            Date.VerbatimFormatStyle(format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                                     timeZone: .current, calendar: .current)
        )
    }
}
