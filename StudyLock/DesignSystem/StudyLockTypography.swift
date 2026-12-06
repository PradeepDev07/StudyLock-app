import SwiftUI

enum StudyLockTypography {
    /// New York-ish editorial display. Used for page titles and the focus stage.
    static let display = Font.system(size: 38, weight: .semibold, design: .serif)
    static let displayLarge = Font.system(size: 46, weight: .semibold, design: .serif)
    static let pageTitle = Font.system(size: 30, weight: .semibold, design: .serif)
    static let sectionTitle = Font.system(size: 15.5, weight: .semibold, design: .default)
    static let cardTitle = Font.system(size: 14, weight: .semibold, design: .default)
    static let body = Font.system(size: 13, weight: .regular, design: .default)
    static let bodyMedium = Font.system(size: 13, weight: .medium, design: .default)
    static let caption = Font.system(size: 11.5, weight: .regular, design: .default)
    static let eyebrow = Font.system(size: 10.5, weight: .semibold, design: .default)
    static let badge = Font.system(size: 10.5, weight: .semibold, design: .default)
    static let metricValue = Font.system(size: 29, weight: .semibold, design: .serif).monospacedDigit()
    static let heroTimer = Font.system(size: 68, weight: .medium, design: .rounded).monospacedDigit()
    static let compactTimer = Font.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit()
    static let monoCode = Font.system(size: 12.5, weight: .medium, design: .monospaced)
}
