import Charts
import SwiftUI

/// Month-by-month spending trend. Every point is pre-computed by
/// `SpendingTrendBuilder` on top of `BudgetEngine`, so the charts and the
/// summary tab never disagree about what a month cost.
struct SpendingTrendView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var months = 6

    private static let ranges = [3, 6, 12]

    private var points: [MonthlySpendPoint] {
        model.spendingTrend(months: months)
    }

    private var average: Money { points.averageSpend }

    private var currentMonth: MonthlySpendPoint? { points.last }

    private var hasActivity: Bool { points.contains(where: \.hasActivity) }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.sectionSpacing) {
                rangePicker
                overviewCard
                chartCard
                listCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(model.t("trend.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Range

    private var rangePicker: some View {
        Picker(model.t("trend.range"), selection: $months) {
            ForEach(Self.ranges, id: \.self) { count in
                Text(model.t("trend.months", count)).tag(count)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel(model.t("trend.range"))
    }

    // MARK: - Headline

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(
                title: model.t("trend.average"),
                caption: model.t("trend.subtitle"),
                systemImage: "chart.bar.xaxis"
            )

            Text(model.money(average))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Color.primary)
                .accessibilityLabel(model.t("trend.average") + ": " + model.money(average))

            HStack(alignment: .top, spacing: 14) {
                statBlock(
                    title: model.t("trend.thisMonth"),
                    value: model.money(currentMonth?.totalSpend ?? 0)
                )
                Divider().overlay(Theme.stroke)
                statBlock(
                    title: model.t("trend.vsLastMonth"),
                    value: changeAmountText
                )
            }

            if let delta = points.changeFromPrevious() {
                Label(changeText(delta), systemImage: changeSymbol(delta))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(changeTint(delta))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardSurface()
    }

    private func statBlock(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Chart

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: model.t("trend.chart.title"), systemImage: "chart.bar.fill")

            if hasActivity {
                spendingChart
                Text(model.t("trend.chart.caption"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(model.t("trend.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
            }
        }
        .cardSurface()
    }

    private var spendingChart: some View {
        Chart {
            ForEach(points) { point in
                bar(point, bucket: .fixedBills, amount: point.fixedBills)
                bar(point, bucket: .dailyNeeds, amount: point.needsSpend)
                bar(point, bucket: .dailyLeaks, amount: point.leaksSpend)
            }

            RuleMark(y: .value(model.t("trend.chart.average"), average.chartValue))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(.secondary)
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text(model.t("trend.chart.average"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
        }
        .chartForegroundStyleScale(
            domain: [bucketKey(.fixedBills), bucketKey(.dailyNeeds), bucketKey(.dailyLeaks)],
            range: [bucketTint(.fixedBills), bucketTint(.dailyNeeds), bucketTint(.dailyLeaks)]
        )
        .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(model.money(Decimal(amount)))
                            .font(.caption2)
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: months > 6 ? 2 : 1)) { _ in
                AxisGridLine()
                AxisValueLabel(
                    format: .dateTime.month(.abbreviated).locale(model.locale),
                    centered: true
                )
            }
        }
        .frame(height: 230)
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.t("trend.a11y.chart", model.money(average)))
    }

    private func bar(
        _ point: MonthlySpendPoint,
        bucket: ExpenseBucket,
        amount: Money
    ) -> some ChartContent {
        BarMark(
            x: .value(model.t("chart.month"), point.monthStart, unit: .month),
            y: .value(model.t("chart.bucket"), amount.chartValue)
        )
        .foregroundStyle(by: .value(model.t("chart.bucket"), bucketKey(bucket)))
        .cornerRadius(4)
    }

    // MARK: - Month list

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: model.t("trend.list.title"), systemImage: "calendar")

            ForEach(Array(points.reversed())) { point in
                if point.id != currentMonth?.id {
                    Divider().overlay(Theme.stroke)
                }
                monthRow(point)
            }
        }
        .cardSurface()
    }

    private func monthRow(_ point: MonthlySpendPoint) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(monthTitle(point.monthStart))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(model.money(point.totalSpend))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(
                    model.t(
                        "trend.row.detail",
                        model.money(point.fixedBills),
                        model.money(point.variableSpend)
                    )
                )
                Spacer(minLength: 8)
                if point.savingsSetAside > 0 {
                    Text(model.t("trend.saved", model.money(point.savingsSetAside)))
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            model.t(
                "trend.a11y.row",
                monthTitle(point.monthStart),
                model.money(point.totalSpend),
                model.money(point.savingsSetAside)
            )
        )
    }

    // MARK: - Formatting

    private func monthTitle(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year().locale(model.locale))
    }

    private func bucketKey(_ bucket: ExpenseBucket) -> String {
        model.bucketName(bucket)
    }

    private var changeAmountText: String {
        guard let delta = points.changeFromPrevious() else {
            return model.t("trend.change.none")
        }
        return model.money(abs(delta))
    }

    private func changeText(_ delta: Money) -> String {
        if abs(delta) < 1 {
            return model.t("trend.change.same")
        }
        let amount = model.money(abs(delta))
        return delta > 0
            ? model.t("trend.change.up", amount)
            : model.t("trend.change.down", amount)
    }

    private func changeSymbol(_ delta: Money) -> String {
        if abs(delta) < 1 {
            return "equal"
        }
        return delta > 0 ? "arrow.up.right" : "arrow.down.right"
    }

    private func changeTint(_ delta: Money) -> Color {
        if abs(delta) < 1 {
            return .secondary
        }
        return delta > 0 ? Theme.warning : Theme.positive
    }
}
