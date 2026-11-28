import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    private enum Field: Hashable {
        case income
        case hourly
        case savings
    }

    @EnvironmentObject private var model: AppViewModel

    @State private var incomeText = ""
    @State private var hourlyText = ""
    @State private var savingsText = ""
    @State private var exportDocument: BackupDocument?
    @State private var isExporting = false
    @State private var isImportingHours = false
    @State private var importSummary: HoursTrackerImportSummary?
    @State private var replacesShifts = false
    @State private var showReplaceConfirm = false
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                currencySection
                moneySection
                hoursSection
                incomeImportSection
                backupSection
                privacySection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .listSectionSpacing(18)
            .listRowSeparatorTint(Theme.stroke)
            .navigationTitle(model.t("tab.settings"))
            .toolbar {
                KeyboardDoneToolbar(title: model.t("common.done")) {
                    focusedField = nil
                }
            }
            // Tapping anywhere that is not an interactive control drops the
            // keyboard; buttons and pickers still receive their own taps.
            .onTapGesture { focusedField = nil }
            .onAppear(perform: syncDrafts)
            .onChange(of: model.state.settings) { _, _ in
                syncDrafts()
            }
            .fileImporter(
                isPresented: $isImportingHours,
                allowedContentTypes: [.json]
            ) { result in
                handleImport(result)
            }
            .alert(
                model.t("hours.replace.confirm.title"),
                isPresented: $showReplaceConfirm,
                presenting: replacesShifts
            ) { _ in
                Button(model.t("hours.replace.confirm.ok"), role: .destructive) {
                    replacesShifts = false
                    importSummary = model.importHoursTrackerFromBridge(replace: true)
                }
            } message: { isPresented in
                if isPresented {
                    return Text(model.t("hours.replace.confirm.body"))
                }
                return Text("").accessibilityHidden(true)
            })
            .sheet(item: $importSummary) { summary in
                HoursImportSummaryView(summary: summary)
            }
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "paycheckguard-backup"
            ) { _ in
                exportDocument = nil
            }
        }
    }

    // MARK: - Sections

    private var languageSection: some View {
        Section {
            pickerRow(
                title: model.t("settings.language.title"),
                systemImage: "globe",
                selection: languageBinding
            ) {
                Text(model.t("settings.language.system")).tag(nil as String?)
                ForEach(Localizer.supportedLanguages, id: \.self) { code in
                    Text(Localizer.nativeNames[code] ?? code).tag(Optional(code))
                }
            }
        } footer: {
            Text(model.t("settings.language.hint"))
                .font(.caption)
        }
        .listRowBackground(Theme.surface)
    }

    private var currencySection: some View {
        Section {
            pickerRow(
                title: model.t("settings.currency.title"),
                systemImage: "banknote",
                selection: currencyBinding
            ) {
                Text(model.t("settings.currency.device", model.deviceCurrencyCode))
                    .tag(nil as String?)
                ForEach(model.currencyOptions, id: \.self) { code in
                    Text(code + " — " + currencyName(code)).tag(Optional(code))
                }
            }
        } footer: {
            Text(model.t("settings.currency.hint"))
                .font(.caption)
        }
        .listRowBackground(Theme.surface)
    }

    private var moneySection: some View {
        Section {
            moneyRow(model.t("settings.income.title"), text: $incomeText, field: .income) { value in
                model.setMonthlyNetIncome(value)
            }
            moneyRow(model.t("settings.hourly.title"), text: $hourlyText, field: .hourly) { value in
                model.setNetHourlyRate(value)
            }
            moneyRow(model.t("settings.savings.title"), text: $savingsText, field: .savings) { value in
                model.setSavingsTarget(value)
            }
        } header: {
            sectionHeader(model.t("settings.money.title"), systemImage: "creditcard")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.t("settings.income.hint"))
                Text(model.t("settings.hourly.hint"))
                Text(model.t("settings.savings.hint"))
            }
            .font(.caption)
        }
        .listRowBackground(Theme.surface)
    }

    private var hoursSection: some View {
        Section {
            Text(model.t("hours.body"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                isImportingHours = true
            } label: {
                Label(model.t("hours.import"), systemImage: "doc.badge.arrow.up")
                    .frame(minHeight: Theme.minimumTouchTarget)
            }

            if model.isHoursBridgeAvailable {
                Button {
                    importSummary = model.importHoursTrackerFromBridge(replace: replacesShifts)
                } label: {
                    Label(model.t("hours.import.bridge"), systemImage: "arrow.triangle.2.circlepath")
                        .frame(minHeight: Theme.minimumTouchTarget)
                }
            }

            Toggle(model.t("hours.replace"), isOn: $replacesShifts)
                .tint(Theme.accent)
                .frame(minHeight: Theme.minimumTouchTarget)

            Text(model.t("hours.replace.hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.hasImportedShifts && replacesShifts {
                HStack {
                    Label(
                        model.t("hours.count", model.state.shifts.count),
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(model.money(model.currentPeriodEarnings))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                        Text(model.t("hours.currentPeriod"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            sectionHeader(model.t("hours.title"), systemImage: "clock.badge.checkmark")
        }
        .listRowBackground(Theme.surface)
    }

    private var incomeImportSection: some View {
        Section {
            Text(model.t("settings.import.body"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Button {
                model.importFromBridge()
            } label: {
                Label(model.t("settings.import.button"), systemImage: "arrow.down.doc")
                    .frame(minHeight: Theme.minimumTouchTarget)
            }
            if let source = model.state.settings.lastImportSource,
               let date = model.state.settings.lastImportAt {
                Text(
                    model.t(
                        "settings.import.last",
                        source,
                        date.formatted(
                            Date.FormatStyle(date: .abbreviated, time: .shortened).locale(model.locale)
                        )
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if !model.isBridgeAvailable {
                Text(model.t("settings.import.unavailable"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            sectionHeader(model.t("settings.import.title"), systemImage: "square.and.arrow.down")
        }
        .listRowBackground(Theme.surface)
    }

    private var backupSection: some View {
        Section {
            Text(model.t("settings.backup.body"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Button {
                prepareExport()
            } label: {
                Label(model.t("settings.backup.export"), systemImage: "square.and.arrow.up")
                    .frame(minHeight: Theme.minimumTouchTarget)
            }
        } header: {
            sectionHeader(model.t("settings.backup.title"), systemImage: "externaldrive")
        }
        .listRowBackground(Theme.surface)
    }

    private var privacySection: some View {
        Section {
            Text(model.t("settings.privacy.body"))
                .font(.callout)
                .foregroundStyle(.secondary)
            InfoRow(model.t("settings.version")) {
                Text(appVersion)
                    .foregroundStyle(.secondary)
            }
        } header: {
            sectionHeader(model.t("settings.privacy.title"), systemImage: "lock.shield")
        }
        .listRowBackground(Theme.surface)
    }

    // MARK: - Rows

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    /// Title on the leading edge, compact menu picker on the trailing edge.
    /// Keeping both in one stable row prevents the label and value from
    /// drifting apart when a translation wraps or the layout mirrors.
    private func pickerRow<Content: View>(
        title: String,
        systemImage: String,
        selection: Binding<String?>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            Label(title, systemImage: systemImage)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Picker(title, selection: selection) {
                content()
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Theme.accent)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(title)
        }
        .frame(minHeight: Theme.minimumTouchTarget)
    }

    private func moneyRow(
        _ title: String,
        text: Binding<String>,
        field: Field,
        onCommit: @escaping (Money) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 6)

                Text(model.currencySymbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                TextField("0", text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .focused($focusedField, equals: field)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
                    .frame(maxWidth: 150)
                    .accessibilityLabel(title)
                    .onChange(of: text.wrappedValue) { _, newValue in
                        guard let value = AmountInput.parse(newValue, locale: model.locale) else { return }
                        onCommit(value)
                    }
            }
            .frame(minHeight: Theme.minimumTouchTarget)

            if let message = validationMessage(for: text.wrappedValue) {
                Text(message)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.warning)
            }
        }
    }

    private func validationMessage(for text: String) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return AmountInput.parse(text, locale: model.locale) == nil
            ? model.t("settings.amount.invalid")
            : nil
    }

    // MARK: - Bindings

    private var languageBinding: Binding<String?> {
        Binding(
            get: { model.state.settings.languageCode },
            set: { model.setLanguageCode($0) }
        )
    }

    private var currencyBinding: Binding<String?> {
        Binding(
            get: { model.state.settings.currencyCode },
            set: { model.setCurrencyCode($0) }
        )
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return version + " (" + build + ")"
    }

    private func currencyName(_ code: String) -> String {
        model.locale.localizedString(forCurrencyCode: code) ?? code
    }

    // MARK: - Import

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            // Files come from the document picker, so access may be scoped to
            // the picker session. Harmless when the URL is already local.
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url)
                importSummary = model.importHoursTracker(data: data, replace: replacesShifts)
            } catch {
                model.notice = AppViewModel.Notice(
                    kind: .error,
                    message: model.t("error.hours.readFailed")
                )
            }
        case let .failure(error):
            guard (error as NSError).code != NSUserCancelledError else { return }
            model.notice = AppViewModel.Notice(
                kind: .error,
                message: model.t("error.hours.readFailed")
            )
        }
    }

    // MARK: - Drafts

    /// Refills the drafts from the model without clobbering the field the user
    /// is currently typing in.
    private func syncDrafts() {
        let settings = model.state.settings
        if focusedField != .income {
            incomeText = AmountInput.plain(settings.monthlyNetIncome, locale: model.locale)
        }
        if focusedField != .hourly {
            hourlyText = AmountInput.plain(settings.netHourlyRate, locale: model.locale)
        }
        if focusedField != .savings {
            savingsText = AmountInput.plain(settings.savingsTarget, locale: model.locale)
        }
    }

    private func prepareExport() {
        guard let url = model.exportBackup(),
              let data = try? Data(contentsOf: url) else {
            return
        }
        exportDocument = BackupDocument(data: data)
        isExporting = true
    }
}
