import SwiftUI

/// Measures the actual content once per layout pass and gives every tile the
/// same width and height. No geometry preferences, state updates or fixed heights.
struct FluxUniformGrid: Layout {
    var columns = 2
    var spacing: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let count = max(1, min(columns, subviews.count))
        let width = max(0, proposal.width ?? (CGFloat(count) * 320 + CGFloat(count - 1) * spacing))
        let tileWidth = max(0, (width - CGFloat(count - 1) * spacing) / CGFloat(count))
        let height = subviews.map { $0.sizeThatFits(.init(width: tileWidth, height: nil)).height }.max() ?? 0
        let rows = (subviews.count + count - 1) / count
        return CGSize(width: width, height: CGFloat(rows) * height + CGFloat(rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let count = max(1, min(columns, subviews.count))
        let rows = (subviews.count + count - 1) / count
        let width = max(0, (bounds.width - CGFloat(count - 1) * spacing) / CGFloat(count))
        let height = max(0, (bounds.height - CGFloat(rows - 1) * spacing) / CGFloat(rows))
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + CGFloat(index % count) * (width + spacing),
                                   y: bounds.minY + CGFloat(index / count) * (height + spacing)),
                       anchor: .topLeading, proposal: .init(width: width, height: height))
        }
    }
}
