import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppViewModel

    @State private var income: Money = 0
    @State private var hourly: Money = 0
    @State private var savings: Money = 0
    @State private var exportDocument: BackupDocument?
    @State private var isExporting = false

    var body: some View {
        NavigationStack {
            Form {
                Section(model.t("settings.language.title")) {
                    Picker(model.t("settings.language.title"), selection: languageBinding) {
                        Text(model.t("settings.language.system")).tag(nil as String?)
                        ForEach(Localizer.supportedLanguages, id: \.self) { code in
                            Text(Localizer.nativeNames[code] ?? code).tag(Optional(code))
                        }
                    }
                }

                Section(model.t("settings.currency.title")) {
                    Picker(model.t("settings.currency.title"), selection: currencyBinding) {
                        Text(model.t("settings.currency.device", model.deviceCurrencyCode))
                            .tag(nil as String?)
                        ForEach(model.currencyOptions, id: \.self) { code in
                            Text(code + " — " + currencyName(code)).tag(Optional(code))
                        }
                    }
                }

                Section {
                    moneyField(model.t("settings.income.title"), value: $income) { newValue in
                        model.setMonthlyNetIncome(newValue)
                    }
                    moneyField(model.t("settings.hourly.title"), value: $hourly) { newValue in
                        model.setNetHourlyRate(newValue)
                    }
                    moneyField(model.t("settings.savings.title"), value: $savings) { newValue in
                        model.setSavingsTarget(newValue)
                    }
                } header: {
                    Text(model.t("settings.money.title"))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.t("settings.income.hint"))
                        Text(model.t("settings.hourly.hint"))
                        Text(model.t("settings.savings.hint"))
                    }
                    .font(.caption)
                }

                Section {
                    Text(model.t("settings.import.body"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        model.importFromBridge()
                    } label: {
                        Label(model.t("settings.import.button"), systemImage: "arrow.down.doc")
                    }
                    if let source = model.state.settings.lastImportSource,
                       let date = model.state.settings.lastImportAt {
                        Text(
                            model.t(
                                "settings.import.last",
                                source,
                                date.formatted(date: .abbreviated, time: .shortened)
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
                    Text(model.t("settings.import.title"))
                }

                Section {
                    Text(model.t("settings.backup.body"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        prepareExport()
                    } label: {
                        Label(model.t("settings.backup.export"), systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text(model.t("settings.backup.title"))
                }

                Section(model.t("settings.privacy.title")) {
                    Text(model.t("settings.privacy.body"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    InfoRow(model.t("settings.version")) {
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(model.t("tab.settings"))
            .onAppear(perform: syncDrafts)
            .onChange(of: model.state.settings) { _, _ in
                syncDrafts()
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

    private func moneyField(
        _ title: String,
        value: Binding<Money>,
        onCommit: @escaping (Money) -> Void
    ) -> some View {
        TextField(title, value: value, format: .number.precision(.fractionLength(0...2)))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .onChange(of: value.wrappedValue) { _, newValue in
                onCommit(newValue)
            }
    }

    private func syncDrafts() {
        let settings = model.state.settings
        if income != settings.monthlyNetIncome {
            income = settings.monthlyNetIncome
        }
        if hourly != settings.netHourlyRate {
            hourly = settings.netHourlyRate
        }
        if savings != settings.savingsTarget {
            savings = settings.savingsTarget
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
