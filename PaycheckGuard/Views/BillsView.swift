import SwiftUI

struct BillsView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var editingBill: RecurringBill?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    InfoRow(model.t("bills.monthlyTotal")) {
                        Text(model.money(model.snapshot.fixedBillsTotal))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    if model.billsNeedingAmount > 0 {
                        Text(model.t("bills.needingAmount", model.billsNeedingAmount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(model.t("bills.recurring.title")) {
                    ForEach(model.state.bills) { bill in
                        Button {
                            editingBill = bill
                        } label: {
                            HStack(spacing: 12) {
                                Text(model.billName(bill))
                                Spacer(minLength: 8)
                                Text(model.money(bill.monthlyAmount))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.forward")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: deleteBills)

                    Menu {
                        ForEach(ExpenseCategory.allCases.filter { $0.bucket == .fixedBills }) { category in
                            Button(model.categoryName(category)) {
                                model.addBill(category: category)
                            }
                        }
                    } label: {
                        Label(model.t("bills.add"), systemImage: "plus.circle")
                    }
                }

                Section(model.t("bills.leaks.title")) {
                    if model.alerts.isEmpty {
                        Text(model.t("bills.leaks.empty"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.alerts) { alert in
                            LeakAlertRow(alert: alert)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(model.t("tab.bills"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.addPresetBills()
                    } label: {
                        Image(systemName: "square.stack.3d.up")
                    }
                    .accessibilityLabel(model.t("bills.presets"))
                }
            }
            .sheet(item: $editingBill) { bill in
                BillEditorView(bill: bill)
            }
        }
    }

    private func deleteBills(at offsets: IndexSet) {
        let ids = offsets.map { model.state.bills[$0].id }
        for id in ids {
            model.removeBill(id: id)
        }
    }
}

struct BillEditorView: View {
    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss

    let bill: RecurringBill
    @State private var amount: Money = 0
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        model.t("bills.amount"),
                        value: $amount,
                        format: .number.precision(.fractionLength(0...2))
                    )
                    .keyboardType(.decimalPad)
                    TextField(model.t("bills.name.placeholder"), text: $name)
                } footer: {
                    if let average = bill.trailingAverage, average > 0 {
                        Text(model.t("bills.average", model.money(average)))
                    }
                }

                Section {
                    Button {
                        model.updateBillAmount(id: bill.id, amount: amount)
                        model.renameBill(id: bill.id, name: name)
                        dismiss()
                    } label: {
                        Text(model.t("common.save"))
                    }
                }

                Section {
                    Button(role: .destructive) {
                        model.removeBill(id: bill.id)
                        dismiss()
                    } label: {
                        Text(model.t("bills.delete"))
                    }
                }
            }
            .navigationTitle(model.billName(bill))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.t("common.cancel")) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                amount = bill.monthlyAmount
                name = bill.customName ?? ""
            }
        }
        .presentationDetents([.medium, .large])
    }
}
