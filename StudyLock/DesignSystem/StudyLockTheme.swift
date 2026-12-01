import AppKit
import SwiftUI

enum StudyLockTheme {
    static let canvasBackground = dynamicColor(
        light: NSColor(calibratedRed: 0.969, green: 0.973, blue: 0.980, alpha: 1.0), // #F7F8FA
        dark: NSColor(calibratedRed: 0.094, green: 0.098, blue: 0.110, alpha: 1.0)
    )

    static let sidebarBackground = dynamicColor(
        light: NSColor(calibratedRed: 0.945, green: 0.953, blue: 0.965, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.114, green: 0.122, blue: 0.137, alpha: 1.0)
    )

    static let cardSurface = dynamicColor(
        light: NSColor(calibratedRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0), // #FFFFFF
        dark: NSColor(calibratedRed: 0.137, green: 0.145, blue: 0.165, alpha: 1.0)
    )

    static let subtleSurface = dynamicColor(
        light: NSColor(calibratedRed: 0.949, green: 0.957, blue: 0.969, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.173, green: 0.184, blue: 0.208, alpha: 1.0)
    )

    static let hairlineBorder = dynamicColor(
        light: NSColor(calibratedRed: 0.898, green: 0.906, blue: 0.922, alpha: 1.0), // #E5E7EB
        dark: NSColor(calibratedRed: 0.235, green: 0.247, blue: 0.278, alpha: 1.0)
    )

    static let primaryText = dynamicColor(
        light: NSColor(calibratedRed: 0.067, green: 0.094, blue: 0.153, alpha: 1.0), // #111827
        dark: NSColor(calibratedRed: 0.949, green: 0.957, blue: 0.973, alpha: 1.0)
    )

    static let secondaryText = dynamicColor(
        light: NSColor(calibratedRed: 0.294, green: 0.333, blue: 0.388, alpha: 1.0), // #4B5563
        dark: NSColor(calibratedRed: 0.651, green: 0.686, blue: 0.745, alpha: 1.0)
    )

    static let tertiaryText = dynamicColor(
        light: NSColor(calibratedRed: 0.420, green: 0.447, blue: 0.502, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.498, green: 0.533, blue: 0.592, alpha: 1.0)
    )

    static let primaryAccent = dynamicColor(
        light: NSColor(calibratedRed: 0.145, green: 0.388, blue: 0.922, alpha: 1.0), // #2563EB
        dark: NSColor(calibratedRed: 0.314, green: 0.533, blue: 0.980, alpha: 1.0)
    )

    static let activeEmerald = dynamicColor(
        light: NSColor(calibratedRed: 0.020, green: 0.588, blue: 0.412, alpha: 1.0), // #059669
        dark: NSColor(calibratedRed: 0.145, green: 0.769, blue: 0.569, alpha: 1.0)
    )

    static let warningAmber = dynamicColor(
        light: NSColor(calibratedRed: 0.851, green: 0.467, blue: 0.024, alpha: 1.0), // #D97706
        dark: NSColor(calibratedRed: 0.961, green: 0.620, blue: 0.043, alpha: 1.0)
    )

    static let dangerCrimson = dynamicColor(
        light: NSColor(calibratedRed: 0.863, green: 0.149, blue: 0.149, alpha: 1.0), // #DC2626
        dark: NSColor(calibratedRed: 0.937, green: 0.267, blue: 0.267, alpha: 1.0)
    )

    private static func dynamicColor(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}
