import SwiftUI

/// Label/value row that mirrors correctly in RTL layouts.
struct InfoRow<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            content
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }
}

/// Amount with an optional work-hours equivalent underneath.
struct MoneyAmount: View {
    let text: String
    var hours: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(text)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
            if let hours {
                Text(hours)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct Chip: View {
    let title: String
    let isSelected: Bool

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background(
                isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
            )
    }
}

func bucketTint(_ bucket: ExpenseBucket) -> Color {
    switch bucket {
    case .fixedBills:
        return .blue
    case .dailyNeeds:
        return .green
    case .dailyLeaks:
        return .orange
    case .savingsGoal:
        return .purple
    }
}
