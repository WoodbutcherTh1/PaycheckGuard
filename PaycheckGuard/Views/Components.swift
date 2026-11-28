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
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            content
        }
        .accessibilityElement(children: .combine)
    }
}

/// Amount with an optional work-hours equivalent underneath. Amounts are
/// monospaced digits so columns line up in every language.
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

/// Selectable category chip with a clear active state and a full 44pt target.
struct Chip: View {
    let title: String
    var systemImage: String?
    var isSelected: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
            }
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .foregroundStyle(isSelected ? Theme.accent : Color.primary)
        .background(
            isSelected ? Theme.accent.opacity(0.18) : Theme.chipBackground,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(isSelected ? Theme.accent.opacity(0.85) : Theme.stroke, lineWidth: 1)
        )
        .contentShape(Capsule())
    }
}

/// "+ ₪ 20" pill used for quick entry. Tapping adds to the current amount, so
/// several taps compose instead of silently overwriting what was typed.
struct QuickAmountPill: View {
    let title: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "plus")
                .font(.caption2.weight(.bold))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .foregroundStyle(isActive ? Theme.accent : Color.primary)
        .background(
            isActive ? Theme.accent.opacity(0.18) : Theme.chipBackground,
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isActive ? Theme.accent.opacity(0.85) : Theme.stroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// Small status pill for counts and hints.
struct StatusPill: View {
    let text: String
    var tint: Color = Theme.accent

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

func bucketTint(_ bucket: ExpenseBucket) -> Color {
    switch bucket {
    case .fixedBills:
        return .blue
    case .dailyNeeds:
        return Theme.positive
    case .dailyLeaks:
        return Theme.leak
    case .savingsGoal:
        return .purple
    }
}

/// SF Symbol per category. Kept in the view layer so the domain stays free of
/// presentation concerns.
extension ExpenseCategory {
    var symbolName: String {
        Self.symbolNames[self] ?? "tag.fill"
    }

    private static let symbolNames: [ExpenseCategory: String] = [
        .rent: "house.fill",
        .propertyTax: "building.columns.fill",
        .electricity: "bolt.fill",
        .water: "drop.fill",
        .heatingGas: "flame.fill",
        .buildingFee: "building.2.fill",
        .internetMobile: "wifi",
        .groceries: "cart.fill",
        .fuelCommute: "fuelpump.fill",
        .coffeeDrinks: "cup.and.saucer.fill",
        .eatingOut: "fork.knife",
        .subscriptions: "arrow.triangle.2.circlepath",
        .impulseOther: "bag.fill",
        .savingsGoal: "banknote.fill"
    ]
}
