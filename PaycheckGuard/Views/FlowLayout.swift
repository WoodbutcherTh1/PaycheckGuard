import SwiftUI

/// Wraps chips onto as many lines as needed instead of clipping them at the
/// scroll edge. Chips keep their natural width, so RTL and long translations
/// both read cleanly.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var penX: CGFloat = 0
        var penY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widestRow: CGFloat = 0
        let proposalWidth: CGFloat? = maxWidth.isFinite ? maxWidth : nil

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: proposalWidth, height: nil))
            if penX > 0, penX + size.width > maxWidth {
                penX = 0
                penY += lineHeight + lineSpacing
                lineHeight = 0
            }
            penX += size.width + spacing
            widestRow = max(widestRow, penX - spacing)
            lineHeight = max(lineHeight, size.height)
        }

        let width = maxWidth.isFinite ? maxWidth : widestRow
        return CGSize(width: width, height: penY + lineHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var penX = bounds.minX
        var penY = bounds.minY
        var lineHeight: CGFloat = 0

        let availableWidth = bounds.width
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: availableWidth, height: nil))
            if penX > bounds.minX, penX + size.width > bounds.maxX {
                penX = bounds.minX
                penY += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: penX, y: penY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            penX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
