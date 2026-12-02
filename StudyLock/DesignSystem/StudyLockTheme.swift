import SwiftUI

/// Centralized facade exposing dynamic Light/Dark semantic tokens from `AppTheme.colors`.
enum StudyLockTheme {
    static var canvasBackground: Color { AppTheme.colors.canvasBackground }
    static var sidebarBackground: Color { AppTheme.colors.sidebarBackground }
    static var cardSurface: Color { AppTheme.colors.cardSurface }
    static var subtleSurface: Color { AppTheme.colors.subtleSurface }
    static var elevatedSurface: Color { AppTheme.colors.elevatedSurface }
    static var hairlineBorder: Color { AppTheme.colors.hairlineBorder }

    static var primaryText: Color { AppTheme.colors.primaryText }
    static var secondaryText: Color { AppTheme.colors.secondaryText }
    static var tertiaryText: Color { AppTheme.colors.tertiaryText }

    static var primaryAccent: Color { AppTheme.colors.primaryAccent }
    static var accentHover: Color { AppTheme.colors.accentHover }
    static var accentPressed: Color { AppTheme.colors.accentPressed }
    static var accentForeground: Color { AppTheme.colors.accentForeground }
    static var accentText: Color { AppTheme.colors.accentText }
    static var accentSelection: Color { AppTheme.colors.accentSelection }
    static var focusRing: Color { AppTheme.colors.focusRing }

    static var activeEmerald: Color { AppTheme.colors.activeEmerald }
    static var warningAmber: Color { AppTheme.colors.warningAmber }
    static var dangerCrimson: Color { AppTheme.colors.dangerCrimson }
}
