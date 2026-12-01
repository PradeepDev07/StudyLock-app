import SwiftUI

enum StudyLockTypography {
    static let pageTitle = Font.system(size: 24, weight: .semibold, design: .default)
    static let sectionTitle = Font.system(size: 16, weight: .semibold, design: .default)
    static let cardTitle = Font.system(size: 14, weight: .semibold, design: .default)
    static let body = Font.system(size: 13, weight: .regular, design: .default)
    static let bodyMedium = Font.system(size: 13, weight: .medium, design: .default)
    static let caption = Font.system(size: 11.5, weight: .regular, design: .default)
    static let badge = Font.system(size: 11, weight: .medium, design: .default)
    static let metricValue = Font.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit()
    static let heroTimer = Font.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit()
    static let monoCode = Font.system(size: 12.5, weight: .medium, design: .monospaced)
}
