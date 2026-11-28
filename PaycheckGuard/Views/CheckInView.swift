import CoreGraphics
import PhotosUI
import SwiftUI
import UIKit

/// Guided conversational check-in: pick a category, enter an amount, optionally
/// scan a receipt. The primary action lives in a bottom bar so it stays above
/// the keyboard, and recent entries can be edited or deleted in place.
struct CheckInView: View {
    private enum Field: Hashable {
        case amount
        case note
    }

    @EnvironmentObject private var model: AppViewModel

    @State private var selectedCategory: ExpenseCategory = .groceries
    @State private var amountText = ""
    @State private var note = ""
    @State private var editingEntryID: UUID?
    @State private var scannedAmount: Money?

    @State private var isScannerPresented = false
    @State private var isPhotoPickerPresented = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isAnalyzing = false
    @FocusState private var focusedField: Field?

    private let scanner: ReceiptScanning

    init(scanner: ReceiptScanning = VisionReceiptScanner()) {
        self.scanner = scanner
    }

    // MARK: - Derived input state

    private var amount: Money {
        AmountInput.parse(amountText, locale: model.locale) ?? 0
    }

    private var canSave: Bool { amount > 0 }

    private var showsAmountError: Bool {
        !amountText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && amount <= 0
    }

    private var saveTitle: String {
        editingEntryID == nil ? model.t("checkin.save") : model.t("checkin.update")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.sectionSpacing) {
                    headerCard
                    categoryCard
                    amountCard
                    noteCard
                    ReceiptScanCard(
                        isAnalyzing: isAnalyzing,
                        scannedAmount: scannedAmount,
                        onCamera: { isScannerPresented = true },
                        onPhoto: { isPhotoPickerPresented = true }
                    )
                    RecentExpensesCard(
                        entries: model.recentEntries,
                        onEdit: beginEditing,
                        onDelete: delete
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .contentShape(Rectangle())
                .onTapGesture { focusedField = nil }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { saveBar }
            .navigationTitle(model.t("tab.checkin"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        ExpenseHistoryView()
                    } label: {
                        Label(model.t("history.title"), systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityLabel(model.t("history.title"))
                }
                KeyboardDoneToolbar(title: model.t("common.done")) {
                    focusedField = nil
                }
            }
            .sensoryFeedback(.success, trigger: model.state.entries.count)
            .sensoryFeedback(.selection, trigger: selectedCategory)
            .sheet(isPresented: $isScannerPresented) {
                DocumentScannerSheet(
                    onScan: { image in
                        isScannerPresented = false
                        analyze(image)
                    },
                    onCancel: { isScannerPresented = false }
                )
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $isPhotoPickerPresented, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, newValue in
                handlePhoto(newValue)
            }
        }
    }

    // MARK: - Cards

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "sun.max.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text(model.t("checkin.todayTotal", model.money(model.todaySpent)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            Text(model.t("checkin.prompt"))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .cardSurface(
            LinearGradient(
                colors: [Theme.accent.opacity(0.16), Theme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .onTapGesture { focusedField = nil }
    }

    private var categoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(
                title: model.t("checkin.category"),
                systemImage: "square.grid.2x2.fill"
            )

            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(AppViewModel.quickCategories) { category in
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
                    .accessibilityLabel(model.categoryName(category))
                    .accessibilityAddTraits(selectedCategory == category ? [.isSelected] : [])
                    .accessibilityHint(model.t("a11y.category.hint", model.categoryName(category)))
                }
            }
        }
        .cardSurface()
    }

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            editingStrip

            AmountEntry(
                title: model.t("checkin.amount"),
                text: $amountText,
                currencySymbol: model.currencySymbol,
                focus: $focusedField,
                field: .amount,
                prompt: model.t("checkin.amount.placeholder"),
                onSubmit: { focusedField = nil }
            )

            if amount > 0 {
                Text(model.money(amount))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
            }

            Divider().overlay(Theme.stroke)

            quickAmounts
        }
        .cardSurface()
    }

    @ViewBuilder
    private var editingStrip: some View {
        if let editingEntryID, let entry = model.state.entries.first(where: { $0.id == editingEntryID }) {
            HStack(spacing: 8) {
                Label(
                    model.t("checkin.editing", model.categoryName(entry.category)),
                    systemImage: "pencil"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)

                Spacer(minLength: 4)

                Button(model.t("checkin.cancelEdit")) {
                    resetForm()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .frame(minHeight: Theme.minimumTouchTarget)
            }
        }
    }

    private var quickAmounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.t("checkin.quickAmounts.title"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !amountText.isEmpty {
                    Button(model.t("checkin.clearAmount")) {
                        amountText = ""
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.minimumTouchTarget)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppViewModel.quickAmounts, id: \.self) { preset in
                        Button {
                            addQuickAmount(preset)
                        } label: {
                            QuickAmountPill(
                                title: model.money(preset),
                                isActive: amount == preset
                            )
                        }
                        .buttonStyle(PressableButtonStyle())
                        .accessibilityLabel(model.money(preset))
                        .accessibilityHint(model.t("checkin.quickAmounts.hint", model.money(preset)))
                    }
                }
                .padding(.vertical, 1)
                .padding(.trailing, 4)
            }
        }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: model.t("checkin.note"), systemImage: "text.alignleft")
            TextField(model.t("checkin.note.placeholder"), text: $note, axis: .vertical)
                .lineLimit(1...3)
                .focused($focusedField, equals: .note)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    Theme.chipBackground,
                    in: RoundedRectangle(cornerRadius: Theme.compactRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.compactRadius, style: .continuous)
                        .strokeBorder(Theme.stroke, lineWidth: 1)
                }
                .accessibilityLabel(model.t("checkin.note"))
        }
        .cardSurface()
    }

    // MARK: - Save bar

    private var saveBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsAmountError {
                Label(model.t("checkin.invalidAmount"), systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: save) {
                Label(
                    saveTitle,
                    systemImage: editingEntryID == nil ? "plus.circle.fill" : "checkmark.circle.fill"
                )
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.45)
            .accessibilityHint(model.t("checkin.validation.hint"))
        }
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

    // MARK: - Actions

    private func addQuickAmount(_ preset: Money) {
        let current = AmountInput.parse(amountText, locale: model.locale) ?? 0
        amountText = AmountInput.plain(current + preset, locale: model.locale)
        scannedAmount = nil
    }

    private func beginEditing(_ entry: ExpenseEntry) {
        selectedCategory = entry.category
        amountText = AmountInput.plain(entry.amount, locale: model.locale)
        note = entry.note
        editingEntryID = entry.id
        focusedField = .amount
    }

    private func delete(_ entry: ExpenseEntry) {
        model.deleteExpense(id: entry.id)
        if editingEntryID == entry.id {
            resetForm()
        }
    }

    private func save() {
        guard amount > 0 else {
            model.notice = AppViewModel.Notice(kind: .error, message: model.t("checkin.invalidAmount"))
            return
        }

        if let editingEntryID {
            guard model.updateExpense(
                id: editingEntryID,
                category: selectedCategory,
                amount: amount,
                note: note
            ) else {
                return
            }
        } else {
            guard model.addExpense(category: selectedCategory, amount: amount, note: note) else {
                return
            }
        }
        resetForm()
    }

    private func resetForm() {
        amountText = ""
        note = ""
        scannedAmount = nil
        editingEntryID = nil
        focusedField = nil
    }

    // MARK: - Scanning

    private func handlePhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        isAnalyzing = true
        Task { @MainActor in
            defer { isAnalyzing = false }
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let cgImage = image.cgImage else {
                    model.notice = AppViewModel.Notice(kind: .error, message: model.t("checkin.scan.none"))
                    return
                }
                let lines = try await scanner.recognizedLines(in: cgImage)
                applyScan(lines)
            } catch let error {
                _ = error
                model.notice = AppViewModel.Notice(kind: .error, message: model.t("error.scan.failed"))
            }
        }
    }

    private func analyze(_ image: CGImage) {
        isAnalyzing = true
        Task { @MainActor in
            defer { isAnalyzing = false }
            do {
                let lines = try await scanner.recognizedLines(in: image)
                applyScan(lines)
            } catch let error {
                _ = error
                model.notice = AppViewModel.Notice(kind: .error, message: model.t("error.scan.failed"))
            }
        }
    }

    private func applyScan(_ lines: [String]) {
        guard let result = ReceiptAmountParser.parse(lines: lines) else {
            model.notice = AppViewModel.Notice(kind: .error, message: model.t("checkin.scan.none"))
            return
        }
        amountText = AmountInput.plain(result.amount, locale: model.locale)
        scannedAmount = result.amount
    }
}
