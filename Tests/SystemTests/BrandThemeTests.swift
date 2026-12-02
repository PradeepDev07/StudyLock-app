import AppKit
import SwiftData
import SwiftUI
@testable import StudyLock
import XCTest

@MainActor
private final class SpyAppearanceApplier: AppearanceApplying {
    var appliedPreferences: [AppearancePreference] = []

    func applyAppearance(_ preference: AppearancePreference) {
        appliedPreferences.append(preference)
    }
}

final class BrandThemeTests: XCTestCase {
    @MainActor
    func testThemeManagerAppliesPreferencesAndColorScheme() {
        let spy = SpyAppearanceApplier()
        let manager = ThemeManager(initialPreference: .system, appearanceApplier: spy)

        XCTAssertEqual(manager.preference, .system)
        XCTAssertNil(manager.preferredColorScheme)
        XCTAssertEqual(spy.appliedPreferences, [.system])

        manager.apply(.light)
        XCTAssertEqual(manager.preference, .light)
        XCTAssertEqual(manager.preferredColorScheme, .light)
        XCTAssertEqual(spy.appliedPreferences, [.system, .light])

        manager.apply(.dark)
        XCTAssertEqual(manager.preference, .dark)
        XCTAssertEqual(manager.preferredColorScheme, .dark)
        XCTAssertEqual(spy.appliedPreferences, [.system, .light, .dark])

        manager.apply(.system)
        XCTAssertEqual(manager.preference, .system)
        XCTAssertNil(manager.preferredColorScheme)
        XCTAssertEqual(spy.appliedPreferences, [.system, .light, .dark, .system])
    }

    @MainActor
    func testAppPreferencesAppearancePersistsAcrossRestart() throws {
        let schema = Schema([AppPreferences.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])

        let context = ModelContext(container)
        let prefs = AppPreferences()
        XCTAssertEqual(prefs.preferredAppearance, .system)

        prefs.preferredAppearance = .dark
        context.insert(prefs)
        try context.save()

        let relaunchContext = ModelContext(container)
        let fetched = try relaunchContext.fetch(FetchDescriptor<AppPreferences>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.preferredAppearance, .dark)

        let themeManager = ThemeManager(
            initialPreference: fetched.first?.preferredAppearance ?? .system,
            appearanceApplier: SpyAppearanceApplier()
        )
        XCTAssertEqual(themeManager.preference, .dark)
        XCTAssertEqual(themeManager.preferredColorScheme, .dark)
    }

    func testDynamicLightAndDarkThemeSurfacesResolveDistinctPalette() {
        let colors = AppTheme.colors

        XCTAssertEqual(colors.canvasBackgroundPair.light, ThemeRGB(hex: 0xF5F3EE))
        XCTAssertEqual(colors.canvasBackgroundPair.dark, ThemeRGB(hex: 0x191B20))
        XCTAssertEqual(colors.primarySurfacePair.light, ThemeRGB(hex: 0xFFFFFF))
        XCTAssertEqual(colors.primarySurfacePair.dark, ThemeRGB(hex: 0x252832))
        XCTAssertEqual(colors.primaryAccentPair.light, ThemeRGB(hex: 0xFF7900))
        XCTAssertEqual(colors.primaryAccentPair.dark, ThemeRGB(hex: 0xFF7900))
        XCTAssertNotEqual(colors.canvasBackgroundPair.light, colors.canvasBackgroundPair.dark)
        XCTAssertNotEqual(colors.primarySurfacePair.light, colors.primarySurfacePair.dark)
    }

    func testWCAGAAContrastRatiosInLightAndDarkModes() {
        let colors = AppTheme.colors

        // Light mode contrast checks (WCAG AA >= 4.5 for normal text)
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.primaryTextPair.light, colors.canvasBackgroundPair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.primaryTextPair.light, colors.primarySurfacePair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.secondaryTextPair.light, colors.canvasBackgroundPair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.tertiaryTextPair.light, colors.canvasBackgroundPair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.accentTextPair.light, colors.canvasBackgroundPair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.accentTextPair.light, colors.primarySurfacePair.light),
            4.5
        )

        // Dark mode contrast checks (WCAG AA >= 4.5 for normal text)
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.primaryTextPair.dark, colors.canvasBackgroundPair.dark),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.primaryTextPair.dark, colors.primarySurfacePair.dark),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.secondaryTextPair.dark, colors.primarySurfacePair.dark),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.tertiaryTextPair.dark, colors.primarySurfacePair.dark),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.accentTextPair.dark, colors.primarySurfacePair.dark),
            4.5
        )

        // Primary orange CTA button foreground contrast (#191B20 on #FF7900 / #E86D00 / #D85F00)
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.accentForegroundPair.light, colors.primaryAccentPair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.accentForegroundPair.light, colors.accentHoverPair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.accentForegroundPair.light, colors.accentPressedPair.light),
            4.5
        )

        // Semantic status text contrast on surfaces
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.successPair.light, colors.primarySurfacePair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.successPair.dark, colors.primarySurfacePair.dark),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.warningPair.light, colors.primarySurfacePair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.warningPair.dark, colors.primarySurfacePair.dark),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.dangerPair.light, colors.primarySurfacePair.light),
            4.5
        )
        XCTAssertGreaterThanOrEqual(
            ThemeRGB.contrastRatio(colors.dangerPair.dark, colors.primarySurfacePair.dark),
            4.5
        )
    }
}
