import CoreGraphics
import PhotosUI
import SwiftUI
import UIKit
import VisionKit

/// Guided conversational check-in: one question, chips for the usual suspects,
/// quick amounts, and an on-device receipt scan.
struct CheckInView: View {
    @EnvironmentObject private var model: AppViewModel

    @State private var selectedCategory: ExpenseCategory = .groceries
    @State private var amount: Money = 0
    @State private var note = ""
    @State private var scannedAmount: Money?

    @State private var isScannerPresented = false
    @State private var isPhotoPickerPresented = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isAnalyzing = false

    private let scanner: ReceiptScanning

    init(scanner: ReceiptScanning = VisionReceiptScanner()) {
        self.scanner = scanner
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(model.t("checkin.prompt"))
                        .font(.headline)
                    Text(model.t("checkin.todayTotal", model.money(model.todaySpent)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Section(model.t("checkin.category")) {
                    categoryChips
                }

                Section(model.t("checkin.amount")) {
                    TextField(
                        model.t("checkin.amount"),
                        value: $amount,
                        format: .number.precision(.fractionLength(0...2))
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.title2.weight(.semibold))

                    quickAmounts
                }

                Section(model.t("checkin.note")) {
                    TextField(model.t("checkin.note.placeholder"), text: $note, axis: .vertical)
                        .lineLimit(1...3)
                }

                scanSection

                Section {
                    Button(action: save) {
                        Text(model.t("checkin.save"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(amount <= 0)
                }
            }
            .navigationTitle(model.t("tab.checkin"))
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

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AppViewModel.quickCategories) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Chip(title: model.categoryName(category), isSelected: selectedCategory == category)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var quickAmounts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AppViewModel.quickAmounts, id: \.self) { preset in
                    Button {
                        amount = preset
                    } label: {
                        Chip(title: model.money(preset), isSelected: amount == preset)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var scanSection: some View {
        Section(model.t("checkin.scan.title")) {
            if VNDocumentCameraViewController.isSupported {
                Button {
                    isScannerPresented = true
                } label: {
                    Label(model.t("checkin.scan.camera"), systemImage: "doc.text.viewfinder")
                }
            }
            Button {
                isPhotoPickerPresented = true
            } label: {
                Label(model.t("checkin.scan.photo"), systemImage: "photo")
            }
            if isAnalyzing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(model.t("checkin.scan.reading"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let scannedAmount {
                Label(
                    model.t("checkin.scan.found", model.money(scannedAmount)),
                    systemImage: "checkmark.seal.fill"
                )
                .font(.caption)
                .foregroundStyle(.green)
            }
        }
    }

    private func save() {
        guard model.addExpense(category: selectedCategory, amount: amount, note: note) else {
            return
        }
        amount = 0
        note = ""
        scannedAmount = nil
    }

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
            } catch {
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
            } catch {
                model.notice = AppViewModel.Notice(kind: .error, message: model.t("error.scan.failed"))
            }
        }
    }

    private func applyScan(_ lines: [String]) {
        guard let result = ReceiptAmountParser.parse(lines: lines) else {
            model.notice = AppViewModel.Notice(kind: .error, message: model.t("checkin.scan.none"))
            return
        }
        amount = result.amount
        scannedAmount = result.amount
    }
}
