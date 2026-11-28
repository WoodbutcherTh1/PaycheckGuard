import SwiftUI

/// Sheet for changing a recurring bill's amount and label. Editing is explicit:
/// the amount archives the old value only when saved, so the leak detector keeps
/// an honest history.
struct BillEditorView: View {
    private enum Field: Hashable {
        case amount
        case name
    }

    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss

    let bill: RecurringBill

    @State private var amountText = ""
    @State private var name = ""
    @FocusState private var focusedField: Field?

    private var amount: Money {
        AmountInput.parse(amountText, locale: model.locale) ?? 0
    }

    private var hasInvalidAmount: Bool {
        !amountText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && AmountInput.parse(amountText, locale: model.locale) == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.sectionSpacing) {
                    amountCard
                    nameCard
                    if let average = bill.trailingAverage, average > 0 {
                        historyCard(average)
                    }
                    deleteButton
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .contentShape(Rectangle())
                .onTapGesture { focusedField = nil }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(model.billName(bill))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.t("common.cancel")) {
                        dismiss()
                    }
                }
                KeyboardDoneToolbar(title: model.t("common.done")) {
                    focusedField = nil
                }
            }
            .safeAreaInset(edge: .bottom) { saveBar }
            .onAppear {
                amountText = AmountInput.plain(bill.monthlyAmount, locale: model.locale)
                name = bill.customName ?? ""
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Cards

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            AmountEntry(
                title: model.t("bills.amount"),
                text: $amountText,
                currencySymbol: model.currencySymbol,
                focus: $focusedField,
                field: .amount,
                prompt: model.t("bills.amount.placeholder"),
                onSubmit: { focusedField = nil }
            )

            if hasInvalidAmount {
                Label(model.t("bills.invalidAmount"), systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.warning)
            } else if amount <= 0 {
                Text(model.t("bills.amount.hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(model.money(amount))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
            }
        }
        .cardSurface()
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: model.t("bills.name.title"), systemImage: "textformat")
            TextField(model.t("bills.name.placeholder"), text: $name)
                .focused($focusedField, equals: .name)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .background(
                    Theme.chipBackground,
                    in: RoundedRectangle(cornerRadius: Theme.compactRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.compactRadius, style: .continuous)
                        .strokeBorder(Theme.stroke, lineWidth: 1)
                }
                .accessibilityLabel(model.t("bills.name.title"))
        }
        .cardSurface()
    }

    private func historyCard(_ average: Money) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.t("bills.average", model.money(average)))
                    .font(.subheadline.weight(.medium))
                Text(model.t("bills.history.hint"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .cardSurface()
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            model.removeBill(id: bill.id)
            dismiss()
        } label: {
            Label(model.t("bills.delete"), systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.minimumTouchTarget)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.leak)
        .padding(.vertical, 4)
    }

    // MARK: - Save

    private var saveBar: some View {
        Button(action: saveAndClose) {
            Label(model.t("common.save"), systemImage: "checkmark.circle.fill")
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(hasInvalidAmount)
        .opacity(hasInvalidAmount ? 0.45 : 1)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.stroke)
                .frame(height: 1)
        }
    }

    private func saveAndClose() {
        model.updateBillAmount(id: bill.id, amount: amount)
        model.renameBill(id: bill.id, name: name)
        model.notice = AppViewModel.Notice(kind: .info, message: model.t("bills.updated"))
        dismiss()
    }
}
