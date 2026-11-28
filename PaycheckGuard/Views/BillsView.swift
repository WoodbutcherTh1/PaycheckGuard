import SwiftUI

struct BillsView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var editingBill: RecurringBill?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.sectionSpacing) {
                    totalCard
                    billsCard
                    leaksCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(model.t("tab.bills"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.addPresetBills()
                    } label: {
                        Image(systemName: "square.stack.3d.up")
                            .frame(
                                width: Theme.minimumTouchTarget,
                                height: Theme.minimumTouchTarget
                            )
                    }
                    .accessibilityLabel(model.t("bills.presets"))
                }
            }
            .sheet(item: $editingBill) { bill in
                BillEditorView(bill: bill)
            }
        }
    }

    // MARK: - Total

    private var totalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label(model.t("bills.monthlyTotal"), systemImage: "sum")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if model.billsNeedingAmount > 0 {
                    StatusPill(
                        text: model.t("bills.needingAmount", model.billsNeedingAmount),
                        tint: Theme.warning
                    )
                }
            }

            Text(model.money(model.snapshot.fixedBillsTotal))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            Text(model.t("bills.total.caption"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardSurface(
            LinearGradient(
                colors: [Theme.accent.opacity(0.12), Theme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    // MARK: - Recurring bills

    private var billsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(title: model.t("bills.recurring.title"), systemImage: "repeat.circle.fill")

            if model.state.bills.isEmpty {
                Text(model.t("bills.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)

                Button {
                    model.addPresetBills()
                } label: {
                    Label(model.t("bills.presets"), systemImage: "square.stack.3d.up.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: Theme.minimumTouchTarget)
                }
                .buttonStyle(.plain)
            } else {
                ForEach(model.state.bills) { bill in
                    billRow(bill)
                    if bill.id != model.state.bills.last?.id {
                        Divider().overlay(Theme.stroke)
                    }
                }
            }

            Divider().overlay(Theme.stroke)

            addBillMenu
        }
        .cardSurface()
    }

    private func billRow(_ bill: RecurringBill) -> some View {
        Button {
            editingBill = bill
        } label: {
            HStack(spacing: 12) {
                Image(systemName: bill.category.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(bucketTint(bill.category.bucket))
                    .frame(width: 36, height: 36)
                    .background(bucketTint(bill.category.bucket).opacity(0.14), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.billName(bill))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if bill.monthlyAmount <= 0 {
                        Text(model.t("bills.needsAmount"))
                            .font(.caption2)
                            .foregroundStyle(Theme.warning)
                    } else if let average = bill.trailingAverage, average > 0 {
                        Text(model.t("bills.average", model.money(average)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                Text(bill.monthlyAmount > 0 ? model.money(bill.monthlyAmount) : "\u{2014}")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)

                Image(systemName: "chevron.forward")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .frame(minHeight: Theme.minimumTouchTarget)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(model.billName(bill))
        .accessibilityValue(
            bill.monthlyAmount > 0 ? model.money(bill.monthlyAmount) : model.t("bills.needsAmount")
        )
        .accessibilityHint(model.t("bills.edit.hint"))
        .contextMenu {
            Button(role: .destructive) {
                model.removeBill(id: bill.id)
            } label: {
                Label(model.t("bills.delete"), systemImage: "trash")
            }
        }
    }

    private var addBillMenu: some View {
        Menu {
            ForEach(availableCategories) { category in
                Button(model.categoryName(category)) {
                    model.addBill(category: category)
                }
            }
        } label: {
            Label(model.t("bills.add"), systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: Theme.minimumTouchTarget)
        }
        .accessibilityHint(model.t("bills.add.hint"))
    }

    private var availableCategories: [ExpenseCategory] {
        ExpenseCategory.allCases.filter { category in
            category.bucket == .fixedBills
                && !model.state.bills.contains(where: { $0.category == category })
        }
    }

    // MARK: - Leaks

    private var leaksCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: model.t("bills.leaks.title"), systemImage: "drop.triangle.fill")

            if model.alerts.isEmpty {
                Label(model.t("bills.leaks.empty"), systemImage: "checkmark.seal.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.positive)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.alerts) { alert in
                    LeakAlertRow(alert: alert)
                }
            }
        }
        .cardSurface()
    }
}
