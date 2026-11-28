import Foundation

/// Expense editing and undo, kept out of the main view-model file so the core
/// stays readable. Every path still goes through `persist()` and the same
/// `Decimal`-based state document.
extension AppViewModel {
    /// Newest expenses for the check-in "recent" list.
    var recentEntries: [ExpenseEntry] {
        Array(state.entries.sorted { $0.date > $1.date }.prefix(6))
    }

    /// Edits an existing expense in place. Returns false (and surfaces the
    /// reason) when the amount is invalid or the write fails.
    @discardableResult
    func updateExpense(id: UUID, category: ExpenseCategory, amount: Money, note: String) -> Bool {
        guard let index = state.entries.firstIndex(where: { $0.id == id }) else { return false }
        guard amount > 0 else {
            notice = Notice(kind: .error, message: t("checkin.invalidAmount"))
            return false
        }
        state.entries[index].category = category
        state.entries[index].amount = amount.rounded()
        state.entries[index].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard persist() else { return false }
        undoEntry = nil
        notice = Notice(kind: .info, message: t("checkin.updated"))
        return true
    }

    /// Reverses the last addition or deletion. The entry is toggled by presence,
    /// so the same action covers both directions without extra bookkeeping.
    func undoExpenseChange() {
        guard let entry = undoEntry else { return }
        if let index = state.entries.firstIndex(where: { $0.id == entry.id }) {
            state.entries.remove(at: index)
        } else {
            state.entries.append(entry)
        }
        undoEntry = nil
        guard persist() else { return }
        notice = Notice(kind: .info, message: t("checkin.undone"))
    }

    /// Called when the confirmation banner goes away, so Undo never lingers next
    /// to an unrelated notice.
    func clearUndo() {
        undoEntry = nil
    }

    @discardableResult
    func addExpense(category: ExpenseCategory, amount: Money, date: Date? = nil, note: String = "") -> Bool {
        guard amount > 0 else {
            notice = Notice(kind: .error, message: t("checkin.invalidAmount"))
            return false
        }
        let entry = ExpenseEntry(
            date: date ?? currentDate,
            category: category,
            amount: amount.rounded(),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        state.entries.append(entry)
        guard persist() else { return false }
        undoEntry = entry
        notice = Notice(kind: .info, message: t("checkin.saved"))
        return true
    }

    func deleteExpense(id: UUID) {
        guard let entry = state.entries.first(where: { $0.id == id }) else { return }
        state.entries.removeAll { $0.id == id }
        guard persist() else { return }
        undoEntry = entry
        notice = Notice(kind: .info, message: t("checkin.deleted"))
    }

    // MARK: - Bills

    func updateBillAmount(id: UUID, amount: Money) {
        guard let index = state.bills.firstIndex(where: { $0.id == id }) else { return }
        state.bills[index] = state.bills[index].recording(amount: amount)
        persist()
    }

    func renameBill(id: UUID, name: String?) {
        guard let index = state.bills.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        state.bills[index].customName = (trimmed?.isEmpty ?? true) ? nil : trimmed
        persist()
    }

    func addBill(category: ExpenseCategory) {
        guard !state.bills.contains(where: { $0.category == category }) else {
            notice = Notice(kind: .info, message: t("bills.alreadyExists"))
            return
        }
        state.bills.append(RecurringBill(category: category, monthlyAmount: 0, createdAt: currentDate))
        persist()
    }

    func removeBill(id: UUID) {
        state.bills.removeAll { $0.id == id }
        persist()
    }

    func addPresetBills() {
        let before = state.bills.count
        state.ensurePresetBills(region: region, now: currentDate)
        guard state.bills.count != before else {
            notice = Notice(kind: .info, message: t("bills.alreadyExists"))
            return
        }
        persist()
    }

    /// Bills the user has not given an amount to yet.
    var billsNeedingAmount: Int {
        state.bills.filter { $0.monthlyAmount <= 0 }.count
    }
}
