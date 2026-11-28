import SwiftUI

/// Post-import receipt: what changed, what was skipped, and exactly how much of
/// the earnings HoursTracker computed versus how much was estimated locally.
struct HoursImportSummaryView: View {
    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss

    let summary: HoursTrackerImportSummary

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.sectionSpacing) {
                    headlineCard
                    detailCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(model.t("hours.summary.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.t("common.done")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var headlineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.t("hours.summary.net"), systemImage: "banknote.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(model.money(summary.totalNet))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            Text(model.t("hours.summary.total", summary.affectedCount, model.workHoursText(summary.totalHours)))
                .font(.caption)
                .foregroundStyle(.secondary)

            if summary.estimatedNet > 0 {
                Label(
                    model.t("hours.summary.estimatedNote", model.money(summary.estimatedNet)),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardSurface()
    }

    private var detailCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: model.t("hours.summary.title"), systemImage: "checkmark.seal.fill")

            countRow(model.t("hours.summary.added"), value: summary.added, tint: Theme.positive)
            rowDivider
            countRow(model.t("hours.summary.updated"), value: summary.updated, tint: Theme.accent)
            rowDivider
            countRow(model.t("hours.summary.unchanged"), value: summary.unchanged, tint: .secondary)
            rowDivider
            countRow(model.t("hours.summary.skipped"), value: summary.skipped, tint: Theme.warning)
            rowDivider
            InfoRow(model.t("hours.summary.hours")) {
                Text(hoursText)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }

            if summary.skipped > 0 {
                Text(model.t("hours.summary.skippedNote", summary.skipped))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(model.t("hours.summary.fallbackHint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardSurface()
    }

    private var rowDivider: some View {
        Divider().overlay(Theme.stroke)
    }

    private func countRow(_ title: String, value: Int, tint: Color) -> some View {
        InfoRow(title) {
            Text("\(value)")
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value > 0 ? tint : Color.secondary)
        }
    }

    private var hoursText: String? {
        model.workHoursText(summary.totalHours)
    }
}
