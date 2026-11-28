import SwiftUI

/// Renders a deterministic leak-detector alert in the user's language.
struct LeakAlertRow: View {
    @EnvironmentObject private var model: AppViewModel
    let alert: LeakAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .labelStyle(.titleAndIcon)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let saving {
                Text(saving)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 2)
    }

    private var title: String {
        switch alert.kind {
        case let .billSpike(category, current, average):
            let increase = average > 0 ? (current - average) / average : 0
            return model.t("bills.leak.spike.title", model.categoryName(category), model.percent(increase))
        case let .frequency(category, _, _, _):
            return model.t("bills.leak.frequency.title", model.categoryName(category))
        case .paceOverrun:
            return model.t("bills.leak.pace.title")
        }
    }

    private var detail: String {
        switch alert.kind {
        case let .billSpike(_, current, average):
            return model.t("bills.leak.spike.body", model.money(current), model.money(average))
        case let .frequency(_, count, days, projected):
            return model.t("bills.leak.frequency.body", count, days, model.money(projected))
        case let .paceOverrun(projected, budget):
            return model.t("bills.leak.pace.body", model.money(projected), model.money(budget))
        }
    }

    private var saving: String? {
        guard alert.potentialSaving > 0 else { return nil }
        let hours = model.workHoursText(model.workHours(for: alert.potentialSaving))
            ?? model.t("summary.workHours.unavailable")
        return model.t("bills.leak.saving", model.money(alert.potentialSaving), hours)
    }

    private var symbol: String {
        switch alert.kind {
        case .billSpike:
            return "arrow.up.right.circle.fill"
        case .frequency:
            return "cup.and.saucer.fill"
        case .paceOverrun:
            return "speedometer"
        }
    }
}
