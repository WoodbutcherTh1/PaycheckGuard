import Charts
import SwiftUI

struct SummaryView: View {
    @EnvironmentObject private var model: AppViewModel

    /// Lets the empty state jump straight to the income fields.
    var onOpenSettings: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.sectionSpacing) {
                    heroCard
                    if !model.snapshot.hasIncome {
                        incomePromptCard
                    }
                    overviewCard
                    if model.hasImportedShifts {
                        hoursCard
                    }
                    if let topCategory = model.topCategoryThisMonth {
                        topCategoryCard(topCategory)
                    }
                    trendCard
                    ratiosCard
                    breakdownCard
                    if !model.alerts.isEmpty {
                        alertsCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(model.t("tab.summary"))
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label(model.t("summary.safeToSpend.title"), systemImage: "shield.lefthalf.filled")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                StatusPill(
                    text: model.t("summary.daysLeft", model.remainingDaysInMonth),
                    tint: model.snapshot.isOverBudget ? Theme.warning : Theme.accent
                )
            }

            Text(model.money(model.snapshot.safeToSpendDaily))
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .foregroundStyle(model.snapshot.isOverBudget ? Theme.warning : Color.primary)
                .accessibilityLabel(
                    model.t("summary.safeToSpend.title") + ": " + model.money(model.snapshot.safeToSpendDaily)
                )

            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: monthProgress)
                    .tint(model.snapshot.isOverBudget ? Theme.warning : Theme.accent)
                Text(model.t("summary.monthProgress", model.daysElapsedInMonth, model.daysInMonth))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if model.snapshot.isOverBudget {
                Label(model.t("summary.safeToSpend.overBudget"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(model.t("summary.safeToSpend.caption"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardSurface(heroBackground)
        .accessibilityElement(children: .contain)
    }

    private var heroBackground: LinearGradient {
        let tint = model.snapshot.isOverBudget ? Theme.warning : Theme.accent
        return LinearGradient(
            colors: [tint.opacity(0.22), Theme.surface],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var monthProgress: Double {
        guard model.daysInMonth > 0 else { return 0 }
        return min(max(Double(model.daysElapsedInMonth) / Double(model.daysInMonth), 0), 1)
    }

    // MARK: - Empty income

    private var incomePromptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(model.t("summary.income.title"), systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
            Text(model.t("summary.empty"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                onOpenSettings()
            } label: {
                Label(model.t("summary.empty.action"), systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: Theme.minimumTouchTarget)
            }
            .buttonStyle(.plain)
        }
        .cardSurface()
    }

    // MARK: - Month overview

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            CardHeader(title: model.t("summary.monthOverview.title"), systemImage: "calendar")

            InfoRow(model.t("summary.income.title")) {
                Text(model.money(model.snapshot.monthlyNetIncome))
                    .monospacedDigit()
                    .font(.callout.weight(.medium))
            }
            rowDivider
            InfoRow(model.t("summary.fixedBills.title")) {
                MoneyAmount(
                    text: model.money(model.snapshot.fixedBillsTotal),
                    hours: model.workHoursText(model.workHours(for: model.snapshot.fixedBillsTotal))
                )
            }
            rowDivider
            InfoRow(model.t("summary.variableSpend.title")) {
                MoneyAmount(
                    text: model.money(model.snapshot.variableSpent),
                    hours: model.workHoursText(model.workHours(for: model.snapshot.variableSpent))
                )
            }
            rowDivider
            InfoRow(model.t("summary.savings.title")) {
                VStack(alignment: .trailing, spacing: 5) {
                    Text(model.money(model.snapshot.savingsSaved))
                        .monospacedDigit()
                        .font(.callout.weight(.semibold))
                    if model.snapshot.savingsTarget > 0 {
                        ProgressView(value: model.snapshot.savingsProgress.chartValue)
                            .tint(Theme.accent)
                            .frame(width: 96)
                        Text(model.t("summary.savingsOfTarget", model.money(model.snapshot.savingsTarget)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .cardSurface()
    }

    private var rowDivider: some View {
        Divider().overlay(Theme.stroke)
    }

    // MARK: - HoursTracker pay period

    /// The active pay period's imported earnings, with an explicit opt-in to
    /// use them as monthly income. Manual income stays editable in Settings.
    private var hoursCard: some View {
        let period = model.activePayPeriod
        let estimated = model.currentPeriodEstimatedNet

        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(
                title: model.t("summary.hours.title"),
                caption: payPeriodRange(period),
                systemImage: "clock.badge.checkmark"
            )

            if model.currentPeriodShiftCount > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.money(model.currentPeriodEarnings))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()

                    Spacer(minLength: 6)

                    Text(
                        model.t(
                            "summary.hours.shifts",
                            model.currentPeriodShiftCount,
                            model.workHoursText(model.currentPeriodHours)
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if estimated > 0 {
                    Text(model.t("summary.hours.estimated", model.money(estimated)))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if model.isIncomeSyncedToPayPeriod {
                    Label(model.t("summary.hours.synced"), systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.positive)
                        .frame(minHeight: Theme.minimumTouchTarget)
                } else {
                    Button {
                        model.syncHoursIncome()
                    } label: {
                        Label(model.t("summary.hours.sync"), systemImage: "arrow.down.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: Theme.minimumTouchTarget)
                            .background(
                                Theme.accent.opacity(0.14),
                                in: RoundedRectangle(
                                    cornerRadius: Theme.compactRadius,
                                    style: .continuous
                                )
                            )
                    }
                    .buttonStyle(PressableButtonStyle())
                    .foregroundStyle(Theme.accent)
                    .accessibilityHint(model.t("summary.hours.sync.hint"))
                }
            } else {
                Text(model.t("summary.hours.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardSurface()
    }

    private func payPeriodRange(_ period: DateInterval) -> String {
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(model.locale)
        let lastDay = period.end.addingTimeInterval(-1)
        return model.t(
            "summary.hours.range",
            period.start.formatted(style),
            lastDay.formatted(style)
        )
    }

    private func hoursText(_ hours: Money) -> String {
        hours.formatted(.number.precision(.fractionLength(0...1)))
    }

    // MARK: - Top category

    private func topCategoryCard(_ top: CategoryBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: model.t("summary.topCategory.title"), systemImage: "crown.fill")

            HStack(spacing: 12) {
                Image(systemName: top.category.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(bucketTint(top.category.bucket))
                    .frame(width: 38, height: 38)
                    .background(bucketTint(top.category.bucket).opacity(0.14), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(model.categoryName(top.category))
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.money(top.amount))
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                if let hours = top.workHours, let text = model.workHoursText(hours) {
                    Text(text)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .cardSurface()
    }

    // MARK: - Trend entry point

    private var trendCard: some View {
        NavigationLink {
            SpendingTrendView()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 42, height: 42)
                    .background(Theme.accent.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(model.t("trend.title"))
                        .font(.subheadline.weight(.semibold))
                    Text(model.t("trend.subtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .cardSurface(padding: 16)
        }
        .buttonStyle(PressableButtonStyle())
    }

    // MARK: - Ratios

    private var ratiosCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: model.t("summary.ratios.title"), systemImage: "chart.bar.fill")
            ratioRow(model.t("bucket.dailyNeeds"), ratio: model.snapshot.needsRatio, tint: Theme.positive)
            ratioRow(model.t("bucket.dailyLeaks"), ratio: model.snapshot.leaksRatio, tint: Theme.leak)
            ratioRow(model.t("bucket.savingsGoal"), ratio: model.snapshot.savingsRatio, tint: .purple)
        }
        .cardSurface()
    }

    private func ratioRow(_ title: String, ratio: Money, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer(minLength: 8)
                Text(model.percent(ratio))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(ratio.chartValue, 0), 1))
                .tint(tint)
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Breakdown

    private var breakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(
                title: model.t("summary.breakdown.title", model.currencyDisplayName),
                systemImage: "chart.pie.fill"
            )

            if model.snapshot.breakdown.isEmpty {
                Text(model.t("summary.breakdown.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else {
                breakdownChart
                ForEach(model.snapshot.breakdown) { share in
                    InfoRow(model.categoryName(share.category)) {
                        MoneyAmount(
                            text: model.money(share.amount),
                            hours: model.workHoursText(share.workHours)
                        )
                    }
                }
            }
        }
        .cardSurface()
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
        .padding(.vertical, 6)
        .accessibilityLabel(model.t("summary.breakdown.title", model.currencyDisplayName))
    }

    // MARK: - Alerts

    private var alertsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: model.t("bills.leaks.title"), systemImage: "drop.triangle.fill")
            ForEach(Array(model.alerts.prefix(3))) { alert in
                LeakAlertRow(alert: alert)
            }
        }
        .cardSurface()
    }
}
