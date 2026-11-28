import Charts
import SwiftUI

struct SummaryView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    safeToSpend
                } footer: {
                    Text(model.t("summary.safeToSpend.caption"))
                }

                if !model.snapshot.hasIncome {
                    Section {
                        Text(model.t("summary.empty"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(model.t("summary.monthOverview.title")) {
                    monthOverview
                }

                Section(model.t("summary.ratios.title")) {
                    ratioRow(model.t("bucket.dailyNeeds"), ratio: model.snapshot.needsRatio, tint: .green)
                    ratioRow(model.t("bucket.dailyLeaks"), ratio: model.snapshot.leaksRatio, tint: .orange)
                    ratioRow(model.t("bucket.savingsGoal"), ratio: model.snapshot.savingsRatio, tint: .purple)
                }

                Section(model.t("summary.breakdown.title", model.currencyDisplayName)) {
                    if model.snapshot.breakdown.isEmpty {
                        Text(model.t("summary.breakdown.empty"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        breakdownChart
                        ForEach(model.snapshot.breakdown) { share in
                            breakdownRow(share)
                        }
                    }
                }

                if !model.alerts.isEmpty {
                    Section(model.t("bills.leaks.title")) {
                        ForEach(Array(model.alerts.prefix(3))) { alert in
                            LeakAlertRow(alert: alert)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(model.t("tab.summary"))
        }
    }

    private var safeToSpend: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.t("summary.safeToSpend.title"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text(model.money(model.snapshot.safeToSpendDaily))
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            HStack(spacing: 6) {
                Image(systemName: "calendar")
                Text(model.t("summary.daysLeft", model.remainingDaysInMonth))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            if model.snapshot.isOverBudget {
                Label(model.t("summary.safeToSpend.overBudget"), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var monthOverview: some View {
        Group {
            InfoRow(model.t("summary.income.title")) {
                Text(model.money(model.snapshot.monthlyNetIncome))
                    .monospacedDigit()
            }
            InfoRow(model.t("summary.fixedBills.title")) {
                MoneyAmount(
                    text: model.money(model.snapshot.fixedBillsTotal),
                    hours: model.workHoursText(model.workHours(for: model.snapshot.fixedBillsTotal))
                )
            }
            InfoRow(model.t("summary.variableSpend.title")) {
                MoneyAmount(
                    text: model.money(model.snapshot.variableSpent),
                    hours: model.workHoursText(model.workHours(for: model.snapshot.variableSpent))
                )
            }
            InfoRow(model.t("summary.savings.title")) {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(model.money(model.snapshot.savingsSaved))
                        .monospacedDigit()
                    if model.snapshot.savingsTarget > 0 {
                        ProgressView(value: model.snapshot.savingsProgress.chartValue)
                            .frame(width: 90)
                        Text(model.t("summary.savingsOfTarget", model.money(model.snapshot.savingsTarget)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func ratioRow(_ title: String, ratio: Money, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(model.percent(ratio))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(ratio.chartValue, 0), 1))
                .tint(tint)
        }
        .padding(.vertical, 2)
    }

    private var breakdownChart: some View {
        Chart(model.snapshot.breakdown) { share in
            BarMark(
                x: .value(model.t("chart.amount"), share.amount.chartValue),
                y: .value(model.t("chart.category"), model.categoryName(share.category))
            )
            .foregroundStyle(bucketTint(share.category.bucket))
            .cornerRadius(4)
        }
        .chartXAxis(.hidden)
        .frame(height: CGFloat(max(model.snapshot.breakdown.count, 1)) * 30)
        .padding(.vertical, 8)
        .accessibilityLabel(model.t("summary.breakdown.title", model.currencyDisplayName))
    }

    private func breakdownRow(_ share: CategoryBreakdown) -> some View {
        InfoRow(model.categoryName(share.category)) {
            MoneyAmount(
                text: model.money(share.amount),
                hours: model.workHoursText(share.workHours)
            )
        }
    }
}
