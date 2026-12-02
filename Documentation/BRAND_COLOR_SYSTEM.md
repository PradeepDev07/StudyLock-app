# StudyLock — Brand Color System & Adaptive Theme Architecture

---

## 1. Stage 1 Design Audit Summary

Inspecting the pre-theme StudyLock UI revealed:
- **Off-Brand Palette:** `StudyLockTheme.swift` and `AccentColor.colorset` used electric blue (`#2563EB` Light / `#5088FA` Dark) and cool gray canvases instead of StudyLock's orange, charcoal, and warm ivory identity.
- **Incomplete Token Hierarchy:** Lacked explicit hover (`#E86D00`), pressed (`#D85F00`), selection tint, focus ring (`#FF7900`), distinct `elevatedSurface` (`#343844` Dark), and WCAG-verified `accentText` tokens.
- **Incomplete Appearance Propagation:** `.preferredColorScheme` on `RootContainerView` lacked a centralized `ThemeManager` syncing `NSApplication.shared.appearance`, windows, and presented sheets immediately without restart.
- **Missing Logo Assets:** `AppIcon.appiconset` contained empty placeholders and `OnboardingView` rendered SF Symbol `lock.shield`.

---

## 2. Brand & Adaptive Palette

### Core Brand Tokens
| Token | Hex | Purpose |
|---|---|---|
| **Primary Orange** (`primaryAccent`) | `#FF7900` | Primary CTAs, progress bars, active indicators, focus rings, brand marks |
| **Orange Hover** (`accentHover`) | `#E86D00` | Primary CTA hover fill |
| **Orange Pressed** (`accentPressed`) | `#D85F00` | Primary CTA pressed fill |
| **Charcoal** | `#252832` | Light Mode primary text, Dark Mode primary card surface, brand book silhouette |
| **Warm Ivory** | `#F5F3EE` | Light Mode window canvas, Dark Mode primary text & page highlights |
| **Pure White** | `#FFFFFF` | Light Mode card & elevated surfaces |

### Light Mode Tokens
| Semantic Token | Hex | Role |
|---|---|---|
| `canvasBackground` | `#F5F3EE` | Warm ivory window & scroll background |
| `sidebarBackground` | `#EEECE6` | Warm secondary sidebar chrome |
| `cardSurface` (`primarySurface`) | `#FFFFFF` | Card & panel surface |
| `subtleSurface` (`secondarySurface`) | `#EEECE6` | Inset badges, code chips, subtle wells |
| `elevatedSurface` | `#FFFFFF` | Raised buttons, popovers, active controls |
| `hairlineBorder` | `#DEDBD3` | Crisp 1pt warm neutral card & divider stroke |
| `primaryText` | `#252832` | Headings, body copy (`13.26:1` on ivory, `14.70:1` on white) |
| `secondaryText` | `#626773` | Subtitles, metadata (`5.11:1` on ivory) |
| `tertiaryText` | `#666B78` | Muted captions (`4.81:1` on ivory, `5.33:1` on white — tuned from `#858995` for WCAG AA) |
| `accentText` | `#B54A00` | Accessible orange text links & badges on light surfaces (`4.81:1` on ivory, `5.33:1` on white) |
| `accentForeground` | `#191B20` | Text/icon color inside `#FF7900` fills (`6.55:1` default, `5.57:1` hover, `4.81:1` pressed) |
| `accentSelection` | `#FF7900 @ 12%` | Sidebar selection, selected card tint |
| `focusRing` | `#FF7900` | URL bar & interactive keyboard focus border |

### Dark Mode Tokens (Intentional Charcoal Layering — Zero Pure Black)
| Semantic Token | Hex | Role |
|---|---|---|
| `canvasBackground` | `#191B20` | Deep charcoal window background |
| `sidebarBackground` | `#1E2027` | Distinct sidebar tone slightly above window base |
| `cardSurface` (`primarySurface`) | `#252832` | Charcoal primary cards (`13.26:1` with `#F5F3EE` text) |
| `subtleSurface` (`secondarySurface`) | `#2D303A` | Inset badges & code blocks |
| `elevatedSurface` | `#343844` | Interactive controls, toolbars & raised sheets |
| `hairlineBorder` | `#414550` | Crisp 1pt card & separator border |
| `primaryText` | `#F5F3EE` | Warm ivory text (`13.26:1` on `#252832`, `15.54:1` on `#191B20`) |
| `secondaryText` | `#B4B8C2` | Subtitles, metadata (`7.40:1` on `#252832`) |
| `tertiaryText` | `#8E94A2` | Muted captions (`4.79:1` on `#252832` — tuned from `#858B99` for WCAG AA) |
| `accentText` | `#FF922E` | High-contrast orange text links & labels (`6.66:1` on `#252832`) |
| `accentForeground` | `#191B20` | High-contrast charcoal text inside `#FF7900` fills (`6.55:1`) |
| `accentSelection` | `#FF7900 @ 18%` | Sidebar & card selection tint |
| `focusRing` | `#FF7900` | URL bar & interactive keyboard focus border |

### Semantic Status Palette (Kept Distinct from Brand Orange)
- **Success / Enforced (`activeEmerald`):** Light `#047857`, Dark `#2DD4BF` / `#26C491`
- **Warning (`warningAmber`):** Light `#B45309`, Dark `#F59E0B` (always paired with warning icons — never orange alone)
- **Danger (`dangerCrimson`):** Light `#DC2626`, Dark `#F87171`

---

## 3. Centralized Theme Architecture

- `StudyLock/DesignSystem/ThemeSystem.swift`: Single source of truth for `AppTheme`, `ThemeColors`, `ThemePreference` (`AppearancePreference`: `System`, `Light`, `Dark`), `AppearanceApplying`, and `@MainActor @Observable ThemeManager`.
- `StudyLock/DesignSystem/StudyLockTheme.swift`: Dynamic color accessors delegating cleanly to `AppTheme` tokens.
- Instant Updates: `ThemeManager.apply(_ preference:)` updates both SwiftUI `.preferredColorScheme(...)` across `RootContainerView` + presented sheets and `NSApplication.shared.appearance` immediately without restarting StudyLock, while `AppPreferences` persists the selection in SwiftData.
