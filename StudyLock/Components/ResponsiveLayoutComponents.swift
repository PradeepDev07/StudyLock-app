import SwiftUI

/// Pure deterministic flow-layout geometry shared identically by `WrappingFlowLayout`
/// for both measurement (`sizeThatFits`) and placement (`placeSubviews`), plus unit tests.
struct WrappingFlowGeometry: Sendable {
    struct PlacedItem: Equatable, Sendable {
        let index: Int
        let origin: CGPoint
        let size: CGSize
    }

    struct Arrangement: Equatable, Sendable {
        let totalSize: CGSize
        let items: [PlacedItem]
    }

    static func arrange(
        itemSizes: [CGSize],
        availableWidth: CGFloat?,
        horizontalSpacing: CGFloat,
        verticalSpacing: CGFloat
    ) -> Arrangement {
        guard !itemSizes.isEmpty else {
            return Arrangement(totalSize: .zero, items: [])
        }

        let maxWidth = (availableWidth.flatMap { $0.isFinite ? max(0, $0) : nil }) ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0
        var placed: [PlacedItem] = []
        placed.reserveCapacity(itemSizes.count)

        for (index, rawSize) in itemSizes.enumerated() {
            let clampedWidth = maxWidth.isFinite ? min(rawSize.width, maxWidth) : rawSize.width
            let itemSize = CGSize(width: max(0, clampedWidth), height: max(0, rawSize.height))

            if currentX > 0 && currentX + horizontalSpacing + itemSize.width > maxWidth {
                maxUsedWidth = max(maxUsedWidth, currentX)
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            let originX = currentX == 0 ? 0 : currentX + horizontalSpacing
            placed.append(PlacedItem(
                index: index,
                origin: CGPoint(x: originX, y: currentY),
                size: itemSize
            ))

            currentX = originX + itemSize.width
            rowHeight = max(rowHeight, itemSize.height)
        }

        maxUsedWidth = max(maxUsedWidth, currentX)
        let totalHeight = currentY + rowHeight
        let resolvedWidth = maxWidth.isFinite ? min(maxUsedWidth, maxWidth) : maxUsedWidth

        return Arrangement(
            totalSize: CGSize(width: resolvedWidth, height: totalHeight),
            items: placed
        )
    }
}

/// Wraps horizontal badge/chip collections cleanly onto additional lines without overflowing parent bounds.
struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = StudyLockSpacing.xs
    var verticalSpacing: CGFloat = StudyLockSpacing.xs

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let arrangement = computeArrangement(availableWidth: proposal.width, subviews: subviews)
        return arrangement.totalSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let availableWidth = bounds.width.isFinite ? bounds.width : proposal.width
        let arrangement = computeArrangement(availableWidth: availableWidth, subviews: subviews)
        for item in arrangement.items {
            subviews[item.index].place(
                at: CGPoint(x: bounds.minX + item.origin.x, y: bounds.minY + item.origin.y),
                anchor: .topLeading,
                proposal: ProposedViewSize(item.size)
            )
        }
    }

    private func computeArrangement(availableWidth: CGFloat?, subviews: Subviews) -> WrappingFlowGeometry.Arrangement {
        let finiteWidth = availableWidth.flatMap { $0.isFinite ? max(0, $0) : nil }
        let childProposal: ProposedViewSize = if let finiteWidth {
            ProposedViewSize(width: finiteWidth, height: nil)
        } else {
            .unspecified
        }
        let sizes = subviews.map { $0.sizeThatFits(childProposal) }
        return WrappingFlowGeometry.arrange(
            itemSizes: sizes,
            availableWidth: finiteWidth,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        )
    }
}

/// Centers section content within a vertically scrolling workspace without stretching its height.
struct SectionContentContainer<Content: View>: View {
    private let maxContentWidth: CGFloat?
    private let content: Content

    init(maxContentWidth: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.maxContentWidth = maxContentWidth
        self.content = content()
    }

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = SectionContentMetrics.contentWidth(
                availableWidth: geometry.size.width,
                maxContentWidth: maxContentWidth
            )

            ScrollView {
                content
                    .frame(width: contentWidth, alignment: .leading)
                    .padding(.vertical, StudyLockSpacing.pagePadding)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .background(
                ZStack {
                    StudyLockTheme.canvasBackground
                    RadialGradient(
                        colors: [StudyLockTheme.primaryAccent.opacity(0.055), .clear],
                        center: .topTrailing,
                        startRadius: 10,
                        endRadius: 680
                    )
                    RadialGradient(
                        colors: [StudyLockTheme.elevatedSurface.opacity(0.5), .clear],
                        center: .bottomLeading,
                        startRadius: 10,
                        endRadius: 520
                    )
                }
                .ignoresSafeArea()
            )
        }
        .background(StudyLockTheme.canvasBackground)
    }
}

enum SectionContentMetrics {
    static func contentWidth(availableWidth: CGFloat, maxContentWidth: CGFloat?) -> CGFloat {
        guard availableWidth.isFinite, availableWidth > 0 else { return 0 }
        let paddedWidth = max(0, availableWidth - 2 * StudyLockSpacing.pagePadding)
        let widthLimit = maxContentWidth.flatMap { $0.isFinite ? max(0, $0) : nil } ?? .infinity
        return min(paddedWidth, widthLimit)
    }
}

enum BrowserWorkspaceMetrics {
    static func normalWorkspaceSize(for availableSize: CGSize) -> CGSize {
        CGSize(
            width: workspaceDimension(available: availableSize.width, minimum: 680, maximum: 1_400),
            height: workspaceDimension(available: availableSize.height, minimum: 520, maximum: 960)
        )
    }

    private static func workspaceDimension(
        available: CGFloat,
        minimum: CGFloat,
        maximum: CGFloat
    ) -> CGFloat {
        guard available.isFinite, available > 0 else { return 0 }
        return min(
            available,
            max(min(available, minimum), min(available * 0.6, maximum))
        )
    }
}

/// Deterministic grid and toolbar breakpoints shared across responsive views and automated unit tests.
enum ResponsiveGridMetrics {
    static let browserCompactToolbarBreakpoint: CGFloat = 820

    static let metricAdaptiveColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 205, maximum: 420), spacing: StudyLockSpacing.md, alignment: .top)
    ]

    static let cardAdaptiveColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 320, maximum: 560), spacing: StudyLockSpacing.md, alignment: .top)
    ]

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

    static func usesCompactBrowserToolbar(forWidth availableWidth: CGFloat) -> Bool {
        availableWidth < browserCompactToolbarBreakpoint
    }

    static func adaptiveColumns(count: Int, spacing: CGFloat = StudyLockSpacing.md) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: max(1, count))
    }
}
