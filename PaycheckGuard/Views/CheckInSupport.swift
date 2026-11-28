import SwiftUI
import VisionKit

/// Receipt scan options plus on-device progress and the detected amount.
struct ReceiptScanCard: View {
    @EnvironmentObject private var model: AppViewModel

    let isAnalyzing: Bool
    let scannedAmount: Money?
    let onCamera: () -> Void
    let onPhoto: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(
                title: model.t("checkin.scan.title"),
                caption: model.t("checkin.scan.hint"),
                systemImage: "doc.viewfinder"
            )

            if VNDocumentCameraViewController.isSupported {
                scanButton(title: model.t("checkin.scan.camera"), systemImage: "camera.viewfinder", action: onCamera)
            }
            scanButton(title: model.t("checkin.scan.photo"), systemImage: "photo.on.rectangle", action: onPhoto)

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
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.positive)
            }
        }
        .cardSurface()
    }

    private func scanButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.minimumTouchTarget)
            .background(
                Theme.chipBackground,
                in: RoundedRectangle(cornerRadius: Theme.compactRadius, style: .continuous)
            )
        }
        .buttonStyle(PressableButtonStyle())
    }
}

/// Recent expenses with tap-to-edit and a destructive delete that the banner
/// can immediately undo.
struct RecentExpensesCard: View {
    @EnvironmentObject private var model: AppViewModel

    let entries: [ExpenseEntry]
    let onEdit: (ExpenseEntry) -> Void
    let onDelete: (ExpenseEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: model.t("checkin.recent.title"), systemImage: "clock.arrow.circlepath")

            if entries.isEmpty {
                Text(model.t("checkin.recent.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ForEach(entries) { entry in
                    row(for: entry)
                    if entry.id != entries.last?.id {
                        Divider().overlay(Theme.stroke)
                    }
                }
            }
        }
        .cardSurface()
    }

    private func row(for entry: ExpenseEntry) -> some View {
        HStack(spacing: 4) {
            Button {
                onEdit(entry)
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: entry.category.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(bucketTint(entry.category.bucket))
                        .frame(width: 34, height: 34)
                        .background(bucketTint(entry.category.bucket).opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.categoryName(entry.category))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                        Text(subtitle(for: entry))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Text(model.money(entry.amount))
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                }
                .contentShape(Rectangle())
                .frame(minHeight: Theme.minimumTouchTarget)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(model.t("checkin.editEntry", model.categoryName(entry.category)))
            .accessibilityValue(model.money(entry.amount))
            .accessibilityHint(model.t("checkin.recent.hint"))

            Button(role: .destructive) {
                onDelete(entry)
            } label: {
                Image(systemName: "trash")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.leak)
                    .frame(width: 36, height: Theme.minimumTouchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.t("checkin.delete"))
            .accessibilityHint(model.t("checkin.recent.delete.hint"))
        }
    }

    private func subtitle(for entry: ExpenseEntry) -> String {
        guard entry.note.isEmpty else { return entry.note }
        return entry.date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened).locale(model.locale)
        )
    }
}
