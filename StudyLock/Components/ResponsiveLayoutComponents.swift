import SwiftUI

/// Wraps horizontal badge/chip collections cleanly onto additional lines when space is constrained.
struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = StudyLockSpacing.xs
    var verticalSpacing: CGFloat = StudyLockSpacing.xs

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0
        var totalHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0 && rowWidth + horizontalSpacing + size.width > maxWidth {
                totalWidth = max(totalWidth, rowWidth)
                totalHeight += rowHeight + verticalSpacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = rowWidth == 0 ? size.width : rowWidth + horizontalSpacing + size.width
                rowHeight = max(rowHeight, size.height)
            }
        }

        totalWidth = max(totalWidth, rowWidth)
        totalHeight += rowHeight
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var originX = bounds.minX
        var originY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if originX > bounds.minX && originX + size.width > bounds.maxX {
                originX = bounds.minX
                originY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            subview.place(
                at: CGPoint(x: originX, y: originY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )

            originX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Shared scroll wrapper providing consistent margins and leading title alignment across scrollable views,
/// while allowing pages like Dashboard to expand across wide windows and readable forms to cap line lengths.
struct StudyLockScrollPage<Content: View>: View {
    private let maxContentWidth: CGFloat?
    private let content: Content

    init(maxContentWidth: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.maxContentWidth = maxContentWidth
        self.content = content()
    }

    var body: some View {
        ScrollView {
            Group {
                if let maxContentWidth {
                    content
                        .frame(maxWidth: maxContentWidth, alignment: .leading)
                } else {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(StudyLockSpacing.pagePadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(StudyLockTheme.canvasBackground)
    }
}

/// Deterministic grid column calculations shared by adaptive screens and unit tests.
enum ResponsiveGridMetrics {
    static func metricColumnCount(forWidth availableWidth: CGFloat) -> Int {
        if availableWidth >= 960 { return 4 }
        if availableWidth >= 500 { return 2 }
        return 1
    }

    static func cardColumnCount(forWidth availableWidth: CGFloat) -> Int {
        if availableWidth >= 1060 { return 3 }
        if availableWidth >= 660 { return 2 }
        return 1
    }

    static func adaptiveColumns(count: Int, spacing: CGFloat = StudyLockSpacing.md) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: max(1, count))
    }
}
