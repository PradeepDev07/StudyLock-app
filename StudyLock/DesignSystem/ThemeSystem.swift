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
    // Surfaces
    let canvasBackgroundPair = ThemeColorPair(light: 0xF5F3EE, dark: 0x191B20)
    let sidebarBackgroundPair = ThemeColorPair(light: 0xEEECE6, dark: 0x1E2027)
    let primarySurfacePair = ThemeColorPair(light: 0xFFFFFF, dark: 0x252832)
    let secondarySurfacePair = ThemeColorPair(light: 0xEEECE6, dark: 0x2D303A)
    let elevatedSurfacePair = ThemeColorPair(light: 0xFFFFFF, dark: 0x343844)
    let hairlineBorderPair = ThemeColorPair(light: 0xDEDBD3, dark: 0x414550)

    // Typography
    let primaryTextPair = ThemeColorPair(light: 0x252832, dark: 0xF5F3EE)
    let secondaryTextPair = ThemeColorPair(light: 0x626773, dark: 0xB4B8C2)
    let tertiaryTextPair = ThemeColorPair(light: 0x666B78, dark: 0x8E94A2)

    // Brand Orange Accents
    let primaryAccentPair = ThemeColorPair(light: 0xFF7900, dark: 0xFF7900)
    let accentHoverPair = ThemeColorPair(light: 0xE86D00, dark: 0xE86D00)
    let accentPressedPair = ThemeColorPair(light: 0xD85F00, dark: 0xD85F00)
    let accentForegroundPair = ThemeColorPair(light: 0x191B20, dark: 0x191B20)
    let accentTextPair = ThemeColorPair(light: 0xB54A00, dark: 0xFF922E)
    let accentSelectionPair = ThemeColorPair(light: 0xFF7900, dark: 0xFF7900, lightAlpha: 0.12, darkAlpha: 0.18)
    let focusRingPair = ThemeColorPair(light: 0xFF7900, dark: 0xFF7900)

    // Semantic Status (Kept distinct from Brand Orange)
    let successPair = ThemeColorPair(light: 0x047857, dark: 0x26C491)
    let warningPair = ThemeColorPair(light: 0xB45309, dark: 0xF59E0B)
    let dangerPair = ThemeColorPair(light: 0xDC2626, dark: 0xF87171)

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
        appearanceApplier: (any AppearanceApplying)? = NSAppThemeAppearanceApplier()
    ) {
        self.preference = initialPreference
        self.appearanceApplier = appearanceApplier
        appearanceApplier?.applyAppearance(initialPreference)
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
