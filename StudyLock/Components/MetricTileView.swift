import SwiftUI

struct MetricTileView: View {
    let title: String
    let value: String
    let subtitle: String
    let systemImage: String
    var tone: BadgeTone = .accent

    var body: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                HStack {
                    Text(title)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    Spacer()
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tone.foreground)
                }

                Text(value)
                    .font(StudyLockTypography.metricValue)
                    .foregroundStyle(StudyLockTheme.primaryText)

                Text(subtitle)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
                    .lineLimit(1)
            }
        }
    }
}
