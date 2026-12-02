# StudyLock — UI Layout & Browser Audit

This document records the concrete SwiftUI layout, navigation, and `WKWebView` sizing root causes identified by inspecting the live codebase prior to implementing UI refinements.

---

## 1. Root Layout & Window Architecture Defects

### Issue 1.1 — Universal `ScrollView` + `maxWidth: 1040, alignment: .leading` Wrapper
- **Location:** [`StudyLock/App/RootContainerView.swift`](../StudyLock/App/RootContainerView.swift#L164-L174), [`StudyLock/DesignSystem/StudyLockSpacing.swift`](../StudyLock/DesignSystem/StudyLockSpacing.swift#L16)
- **Cause:** `NavigationSplitView`'s `detail` wrapped `detailContent` unconditionally inside:
  ```swift
  ScrollView {
      VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
          detailContent
      }
      .padding(StudyLockSpacing.pagePadding)
      .frame(maxWidth: StudyLockSpacing.maxContentWidth, alignment: .leading) // 1040pt
      .frame(maxWidth: .infinity, alignment: .topLeading)
  }
  ```
- **Impact:**
  1. Every destination—including Dashboard and Study Browser—was pinned to a `1040pt` leading column regardless of window size, leaving an unused empty strip across the right half of larger monitors and macOS fullscreen spaces.
  2. Nesting `StudyBrowserView` inside an outer vertical `ScrollView` collapsed SwiftUI's vertical height proposal to intrinsic content height, trapping `WKWebView` inside `.frame(minHeight: 460)` ([`StudyBrowserView.swift`](../StudyLock/Features/Browser/StudyBrowserView.swift#L38)) instead of expanding to fill available vertical window space.

### Issue 1.2 — Unmanaged `NavigationSplitView` Visibility
- **Location:** [`StudyLock/App/RootContainerView.swift`](../StudyLock/App/RootContainerView.swift#L147), [`StudyLock/App/StudyLockApp.swift`](../StudyLock/App/StudyLockApp.swift#L100-L112)
- **Cause:** `NavigationSplitView` did not bind `columnVisibility:`, `AppCoordinator` lacked any `SidebarColumnState` / immersive tracking, and `StudyLockApp` omitted `.commands { SidebarCommands() }`.
- **Impact:** Sidebar collapse/expansion could not be observed, preserved across immersive browser mode, or explicitly restored when exiting immersive mode or switching navigation sections.

### Issue 1.3 — Oversized Fixed Minimum Window Masking Narrow-Width Overflow
- **Location:** [`StudyLock/App/StudyLockApp.swift`](../StudyLock/App/StudyLockApp.swift#L105)
- **Cause:** `.frame(minWidth: 940, minHeight: 640)` masked rigid non-wrapping `HStack`s instead of letting Dashboard headers, cards, and browser toolbars adapt cleanly down to narrower desktop/split-screen window sizes.

---

## 2. Dashboard, Cards & Shared Component Defects

### Issue 2.1 — Rigid `HStack`s in Dashboard Header, Active Banner & Metric Tiles
- **Location:** [`StudyLock/Features/Dashboard/DashboardView.swift`](../StudyLock/Features/Dashboard/DashboardView.swift#L60-L186), [`StudyLock/Components/MetricTileView.swift`](../StudyLock/Components/MetricTileView.swift#L10-L33)
- **Cause:**
  - `headerSection` (L128–150) and `activeSessionBanner` (L60–126) used un-wrapped `HStack`s without `ViewThatFits`.
  - `metricsRow` (L152–186) hardcoded a single 4-column `HStack` instead of an adaptive `LazyVGrid`, and `MetricTileView` + `CardContainer` did not fill vertical row height (`maxHeight: .infinity`), allowing mismatched card heights when subtitles wrapped or varied.

### Issue 2.2 — Fixed 2-Column Grids & Crowded Card Footers
- **Location:** [`StudyLock/Features/Dashboard/DashboardView.swift`](../StudyLock/Features/Dashboard/DashboardView.swift#L203-L326)
- **Cause:**
  - `environmentsSection` (L203) and `presetsSection` (L272) hardcoded 2 fixed columns regardless of window width (too cramped at ~760pt and underutilizing width at 1400pt+).
  - Card footers placed 3 `StatusBadge` chips (`policy`, `apps`, `sites`) plus `Spacer()` plus `Start Setup` / `Use` inside a single non-wrapping `HStack` (L227–249, L295–321), crowding labels and actions at ~320pt card widths.
  - Environment titles (`HStack` with `Default` badge, L209–216) lacked wrapping priority/truncation balance for long names.

### Issue 2.3 — `RestrictionStatusCard`, `PresetsOverviewView`, `StudyEnvironmentsView`, & `HistoryView` Wrapping Gaps
- **Location:** [`StudyLock/Components/RestrictionStatusCard.swift`](../StudyLock/Components/RestrictionStatusCard.swift#L36-L84), [`PresetsOverviewView.swift`](../StudyLock/Features/Presets/PresetsOverviewView.swift#L45-L95), [`StudyEnvironmentsView.swift`](../StudyLock/Features/Environments/StudyEnvironmentsView.swift#L19-L157), [`HistoryView.swift`](../StudyLock/Features/History/HistoryView.swift#L29-L115)
- **Cause:** Rigid horizontal `HStack`s for multi-badge metadata, headers, and action button clusters without `ViewThatFits` or chip flow wrapping.

---

## 3. Study Browser & `WKWebView` Defects

### Issue 3.1 — Fixed Height Box + Nested Scroll Container
- **Location:** [`StudyLock/Features/Browser/StudyBrowserView.swift`](../StudyLock/Features/Browser/StudyBrowserView.swift#L37-L46), [`StudyLock/Features/Browser/StudyBrowserView.swift`](../StudyLock/Features/Browser/StudyBrowserView.swift#L145-L163)
- **Cause:** `browserViewport` used `.frame(minHeight: 460)` inside `RootContainerView`'s outer `ScrollView`, and `allowedWebsitesQuickBar` used an inner `.horizontal` `ScrollView`.

### Issue 3.2 — Repeated `WKWebView` Recreation & Missing Fullscreen Support
- **Location:** [`StudyLock/Core/StudyBrowser/StudyWebView.swift`](../StudyLock/Core/StudyBrowser/StudyWebView.swift#L7-L20), [`StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift`](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L61-L67)
- **Cause:**
  - `StudyWebView.makeNSView` allocated a fresh `WKWebView` every time SwiftUI rebuilt `StudyWebView`, rather than resolving a persistent instance retained by `StudyBrowserViewModel`.
  - No immersive in-app browser mode, `Escape` / `Cmd+L` shortcut handling, or `WKPreferences.isElementFullscreenEnabled = true` / `WKWebView.fullscreenState` tracking existed.
