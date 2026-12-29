import AppKit
import SwiftUI

// MARK: - Layout

/// Puts its two children on one line when both fit, otherwise the second goes below.
/// The children stay the same views, so a search field keeps its focus while resizing.
struct FitLine: Layout {
    var spacing: CGFloat = Space.m
    var lineSpacing: CGFloat = Space.s
    /// Smallest useful width of the first child; it wraps down to this before the line breaks.
    var minLeading: CGFloat = 0

    private func arrange(_ width: CGFloat?, _ subviews: Subviews) -> (size: CGSize, places: [(CGPoint, CGSize)]) {
        guard subviews.count == 2 else {
            let size = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
            return (size, [(.zero, size)])
        }
        let trailing = subviews[1].sizeThatFits(.unspecified)
        let ideal = subviews[0].sizeThatFits(.unspecified).width
        let total = width.map { $0.isFinite ? $0 : ideal + spacing + trailing.width } ?? ideal + spacing + trailing.width
        if trailing.width == 0 {
            let size = subviews[0].sizeThatFits(ProposedViewSize(width: total, height: nil))
            return (CGSize(width: total, height: size.height), [(.zero, size), (.zero, .zero)])
        }
        let room = total - spacing - trailing.width
        if room >= (minLeading > 0 ? min(ideal, minLeading) : ideal) - 0.5 {
            let leading = subviews[0].sizeThatFits(ProposedViewSize(width: room, height: nil))
            let height = max(leading.height, trailing.height)
            return (CGSize(width: total, height: height),
                    [(CGPoint(x: 0, y: (height - leading.height) / 2), leading),
                     (CGPoint(x: total - trailing.width, y: (height - trailing.height) / 2), trailing)])
        }
        let leading = subviews[0].sizeThatFits(ProposedViewSize(width: total, height: nil))
        let below = subviews[1].sizeThatFits(ProposedViewSize(width: total, height: nil))
        return (CGSize(width: total, height: leading.height + lineSpacing + below.height),
                [(.zero, leading), (CGPoint(x: 0, y: leading.height + lineSpacing), below)])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, arrange(bounds.width, subviews).places) {
            subview.place(at: CGPoint(x: bounds.minX + place.0.x, y: bounds.minY + place.0.y),
                          proposal: ProposedViewSize(place.1))
        }
    }
}

/// Splits a line by fixed shares, so columns line up from row to row.
struct ShareColumns: Layout {
    let shares: [CGFloat]
    var spacing: CGFloat = Space.m
    /// Columns of unequal height start at the top; cells of a row stay centred.
    var top = false

    private func widths(_ total: CGFloat, _ count: Int) -> [CGFloat] {
        let used = shares.prefix(count).reduce(0, +)
        let room = max(0, total - spacing * CGFloat(max(0, count - 1)))
        return shares.prefix(count).map { room * $0 / max(used, 0.001) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 0)).width
        let height = zip(subviews, widths(total, subviews.count)).map {
            $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height
        }.max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, subviews.count)) {
            subview.place(at: CGPoint(x: x, y: top ? bounds.minY : bounds.midY), anchor: top ? .topLeading : .leading,
                          proposal: ProposedViewSize(width: width, height: nil))
            x += width + spacing
        }
    }
}

/// Detail areas at least this wide use the roomier layout.
let wideDetail: CGFloat = 1040
