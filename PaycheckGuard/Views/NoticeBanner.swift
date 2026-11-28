import SwiftUI

/// Transient confirmation banner. Info notices float in above the content and
/// auto-dismiss; errors stay as alerts so nothing important disappears.
struct NoticeBanner: View {
    @EnvironmentObject private var model: AppViewModel
    let notice: AppViewModel.Notice

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: notice.kind == .error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(notice.kind == .error ? Theme.warning : Theme.accent)
                .accessibilityHidden(true)

            Text(notice.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if model.undoEntry != nil {
                Button(model.t("common.undo")) {
                    model.undoExpenseChange()
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .frame(minHeight: Theme.minimumTouchTarget)
                .accessibilityHint(model.t("a11y.undo.hint"))
            }

            Button {
                model.notice = nil
                model.clearUndo()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(
                        width: Theme.minimumTouchTarget,
                        height: Theme.minimumTouchTarget
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.t("common.close"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(
            Theme.surfaceElevated,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.24), radius: 16, x: 0, y: 8)
        .padding(.horizontal, 16)
    }
}
