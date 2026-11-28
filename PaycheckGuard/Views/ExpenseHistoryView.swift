import SwiftUI

/// Full expense history with category filters. The check-in screen only shows
/// the latest few entries; this is where older ones stay reachable, reviewable,
/// and deletable (with the same undo banner as quick entry).
struct ExpenseHistoryView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var selectedCategory: ExpenseCategory?

    private var entries: [ExpenseEntry] {
        let sorted = model.state.entries.sorted { $0.date > $1.date }
        guard let selectedCategory else { return sorted }
        return sorted.filter { $0.category == selectedCategory }
    }

    private var categories: [ExpenseCategory] {
        let present = Set(model.state.entries.map(\.category))
        return ExpenseCategory.allCases.filter { category in
            present.contains(category) || category == selectedCategory
        }
    }

    private var total: Money {
        entries.map(\.amount).total.rounded()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.sectionSpacing) {
                filterCard
                listCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(model.t("history.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Filters

    private var filterCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(
                title: model.t("history.filter"),
                caption: model.t("history.count", entries.count, model.money(total)),
                systemImage: "line.3.horizontal.decrease.circle"
            )

            if !categories.isEmpty {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    Button {
                        selectedCategory = nil
                    } label: {
                        Chip(
                            title: model.t("history.all"),
                            systemImage: "square.grid.2x2",
                            isSelected: selectedCategory == nil
                        )
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityAddTraits(selectedCategory == nil ? [.isSelected] : [])

                    ForEach(categories) { category in
                        Button {
                            selectedCategory = category
                        } label: {
                            Chip(
                                title: model.categoryName(category),
                                systemImage: category.symbolName,
                                isSelected: selectedCategory == category
                            )
                        }
                        .buttonStyle(PressableButtonStyle())
                        .accessibilityAddTraits(selectedCategory == category ? [.isSelected] : [])
                    }
                }
            }
        }
        .cardSurface()
    }

    // MARK: - Entries

    private var listCard: some View {
        let items = entries
        return VStack(alignment: .leading, spacing: 6) {
            if items.isEmpty {
                Text(model.t("history.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(items) { entry in
                        row(for: entry)
                        if entry.id != items.last?.id {
                            Divider().overlay(Theme.stroke)
                        }
                    }
                }
            }
        }
        .cardSurface()
    }

    private func row(for entry: ExpenseEntry) -> some View {
        HStack(spacing: 11) {
            Image(systemName: entry.category.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(bucketTint(entry.category.bucket))
                .frame(width: 34, height: 34)
                .background(bucketTint(entry.category.bucket).opacity(0.14), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.categoryName(entry.category))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Text(subtitle(for: entry))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(model.money(entry.amount))
                .font(.callout.weight(.semibold))
                .monospacedDigit()

            Button(role: .destructive) {
                model.deleteExpense(id: entry.id)
            } label: {
                Image(systemName: "trash")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.leak)
                    .frame(width: 32, height: Theme.minimumTouchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.t("checkin.delete"))
            .accessibilityHint(model.t("checkin.recent.delete.hint"))
        }
        .frame(minHeight: Theme.minimumTouchTarget)
        .accessibilityElement(children: .contain)
    }

    private func subtitle(for entry: ExpenseEntry) -> String {
        let date = entry.date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened).locale(model.locale)
        )
        return entry.note.isEmpty ? date : entry.note + " · " + date
    }
}
