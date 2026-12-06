import AppKit
import Foundation
import Observation
import SwiftUI

typealias ThemePreference = AppearancePreference

struct ThemeRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(hex: UInt32) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
    }

    var relativeLuminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    static func contrastRatio(_ a: ThemeRGB, _ b: ThemeRGB) -> Double {
        let la = a.relativeLuminance
        let lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    func nsColor(alpha: Double = 1.0) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

struct ThemeColorPair: Equatable, Sendable {
    let light: ThemeRGB
    let dark: ThemeRGB
    let lightAlpha: Double
    let darkAlpha: Double

    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1.0, darkAlpha: Double = 1.0) {
        self.light = ThemeRGB(hex: light)
        self.dark = ThemeRGB(hex: dark)
        self.lightAlpha = lightAlpha
        self.darkAlpha = darkAlpha
    }

    var color: Color {
        let lightNS = light.nsColor(alpha: lightAlpha)
        let darkNS = dark.nsColor(alpha: darkAlpha)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? darkNS : lightNS
        })
    }
}

struct ThemeColors: Sendable {
    // Warm paper surfaces: the canvas should feel like a desk, not a spreadsheet.
    let canvasBackgroundPair = ThemeColorPair(light: 0xF1ECE2, dark: 0x101215)
    let sidebarBackgroundPair = ThemeColorPair(light: 0x17191D, dark: 0x0B0D10)
    let primarySurfacePair = ThemeColorPair(light: 0xFFFCF7, dark: 0x1A1D22)
    let secondarySurfacePair = ThemeColorPair(light: 0xE9E2D6, dark: 0x24282E)
    let elevatedSurfacePair = ThemeColorPair(light: 0xFFFFFF, dark: 0x2A2E35)
    let hairlineBorderPair = ThemeColorPair(light: 0xDFD6C7, dark: 0x343941)

    // Ink on paper.
    let primaryTextPair = ThemeColorPair(light: 0x1D2025, dark: 0xF4EEE4)
    let secondaryTextPair = ThemeColorPair(light: 0x62625C, dark: 0xB7B2A8)
    let tertiaryTextPair = ThemeColorPair(light: 0x6D6A62, dark: 0x8E8A82)

    // A deeper, less "safety orange" brand accent.
    let primaryAccentPair = ThemeColorPair(light: 0xE55B05, dark: 0xFF8A3D)
    let accentHoverPair = ThemeColorPair(light: 0xE2630C, dark: 0xFF9B57)
    let accentPressedPair = ThemeColorPair(light: 0xD85700, dark: 0xE8782F)
    let accentForegroundPair = ThemeColorPair(light: 0x1D1209, dark: 0x1A1008)
    let accentTextPair = ThemeColorPair(light: 0xA83F00, dark: 0xFFA66B)
    let accentSelectionPair = ThemeColorPair(light: 0xE55B05, dark: 0xFF8A3D, lightAlpha: 0.12, darkAlpha: 0.18)
    let focusRingPair = ThemeColorPair(light: 0xE55B05, dark: 0xFF8A3D)

    // Semantic status, deliberately distinct from the brand accent.
    let successPair = ThemeColorPair(light: 0x1F7A55, dark: 0x4BD3A0)
    let warningPair = ThemeColorPair(light: 0xA85A07, dark: 0xF3B45C)
    let dangerPair = ThemeColorPair(light: 0xC0392B, dark: 0xFF7B72)

    // The sidebar stays ink-dark in both appearances. It gives the app a spine.
    let sidebarTextPair = ThemeColorPair(light: 0xF3EEE5, dark: 0xF3EEE5)
    let sidebarSecondaryTextPair = ThemeColorPair(light: 0x9D998F, dark: 0x9D998F)
    let sidebarHoverPair = ThemeColorPair(light: 0x22252B, dark: 0x181B20)
    let sidebarSelectedPair = ThemeColorPair(light: 0x2B2F37, dark: 0x20242B)
    let sidebarHairlinePair = ThemeColorPair(light: 0x2F333A, dark: 0x25292F)

    var canvasBackground: Color { canvasBackgroundPair.color }
    var sidebarBackground: Color { sidebarBackgroundPair.color }
    var cardSurface: Color { primarySurfacePair.color }
    var subtleSurface: Color { secondarySurfacePair.color }
    var elevatedSurface: Color { elevatedSurfacePair.color }
    var hairlineBorder: Color { hairlineBorderPair.color }

    var primaryText: Color { primaryTextPair.color }
    var secondaryText: Color { secondaryTextPair.color }
    var tertiaryText: Color { tertiaryTextPair.color }

    var primaryAccent: Color { primaryAccentPair.color }
    var accentHover: Color { accentHoverPair.color }
    var accentPressed: Color { accentPressedPair.color }
    var accentForeground: Color { accentForegroundPair.color }
    var accentText: Color { accentTextPair.color }
    var accentSelection: Color { accentSelectionPair.color }
    var focusRing: Color { focusRingPair.color }

    var activeEmerald: Color { successPair.color }
    var warningAmber: Color { warningPair.color }
    var dangerCrimson: Color { dangerPair.color }

    var sidebarText: Color { sidebarTextPair.color }
    var sidebarSecondaryText: Color { sidebarSecondaryTextPair.color }
    var sidebarHover: Color { sidebarHoverPair.color }
    var sidebarSelected: Color { sidebarSelectedPair.color }
    var sidebarHairline: Color { sidebarHairlinePair.color }
}

enum AppTheme {
    static let colors = ThemeColors()
}

@MainActor
protocol AppearanceApplying: AnyObject {
    func applyAppearance(_ preference: AppearancePreference)
}

@MainActor
final class NSAppThemeAppearanceApplier: AppearanceApplying {
    func applyAppearance(_ preference: AppearancePreference) {
        let app = NSApplication.shared
        switch preference {
        case .system:
            app.appearance = nil
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
@Observable
final class ThemeManager {
    private(set) var preference: AppearancePreference
    private let appearanceApplier: (any AppearanceApplying)?

    init(
        initialPreference: AppearancePreference = .system,
        appearanceApplier: (any AppearanceApplying)? = nil
    ) {
        self.preference = initialPreference
        let resolvedApplier = appearanceApplier ?? NSAppThemeAppearanceApplier()
        self.appearanceApplier = resolvedApplier
        resolvedApplier.applyAppearance(initialPreference)
    }

    var preferredColorScheme: ColorScheme? {
        switch preference {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func apply(_ newPreference: AppearancePreference) {
        guard preference != newPreference else {
            appearanceApplier?.applyAppearance(newPreference)
            return
        }
        preference = newPreference
        appearanceApplier?.applyAppearance(newPreference)
    }
}
