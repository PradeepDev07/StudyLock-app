# StudyLock — UI Bug Audit

**Scope:** Confirmed SwiftUI layout, responsive sizing, Study Browser tab chrome, fullscreen state, and alignment issues derived directly from source inspection (`main` at `c2a1800` / `3ec64bb`). Confirmed code defects are separated cleanly from interactive macOS GUI behaviors that require live macOS verification.

---

## 1. Confirmed Layout & Browser Defects

### Bug A — `WrappingFlowLayout` overflows bounds and disagrees between `sizeThatFits` and `placeSubviews`
- **File / Component:** [StudyLock/Components/ResponsiveLayoutComponents.swift](../StudyLock/Components/ResponsiveLayoutComponents.swift#L4-L65) (`WrappingFlowLayout`)
- **Root Cause:**
  1. Line 20 calls `subview.sizeThatFits(.unspecified)`, ignoring `proposal.width`. Any chip/badge wider than container `maxWidth` pushes `rowWidth` past `maxWidth` and returns `totalWidth > proposal.width`.
  2. When `proposal.width == nil` (`ProposedViewSize.unspecified`), `maxWidth` becomes `.infinity` (laying out on one row), whereas `placeSubviews` uses concrete `bounds.maxX` and wraps onto multiple rows—causing bottom-row height under-reporting and clipping.
  3. Line 21 (`rowWidth + horizontalSpacing + size.width > maxWidth`) vs line 49 (`originX + size.width > bounds.maxX`) compute wrap boundaries differently (cumulative `bounds.minX + ...` with trailing spacing vs `rowWidth`).
- **Visual Manifestation:** Wrapped badges/chips extend horizontally outside narrow cards (`760×540`) or clip their bottom row vertically.
- **Proposed Fix:** Share a single deterministic row-arrangement helper used identically by `sizeThatFits` and `placeSubviews`; bound child width proposals to `maxWidth` when finite; clamp placed child proposals safely within `availableWidth`.
- **Verification:** Add unit tests using SwiftUI `Layout` geometry (`sizeThatFits` + `placeSubviews` via `Mock` / hosted layout metrics helper matching the exact placement algorithm) for empty, single wide child, multi-row wrap, and finite/`nil` proposals.

---

### Bug B — `StudyBrowserView` splits `StudyWebView` into two `_ConditionalContent` branches
- **File / Component:** [StudyLock/Features/Browser/StudyBrowserView.swift](../StudyLock/Features/Browser/StudyBrowserView.swift#L60-L75) (`browserContainer`)
- **Root Cause:** `if isImmersive { browserViewport ... } else { browserViewport ... }` causes SwiftUI to treat normal mode and immersive mode as distinct structural view branches, tearing down and recreating the `StudyWebView` (`NSViewRepresentable`) wrapper whenever `coordinator.isBrowserImmersive` toggles.
- **Visual Manifestation:** Frame flicker, focus loss, or NSView re-parenting jitter on immersive toggle.
- **Proposed Fix:** Render ONE unconditional `browserViewport` container with ternary `.clipShape`, `.overlay`, `.padding`, and `.frame` modifiers so `StudyWebView` maintains stable SwiftUI identity across Normal, Browser Immersive, and Native Fullscreen modes.
- **Verification:** Confirm `browser.resolveOrCreateWebView()` identity, `currentURL`, and navigation history remain untouched across all transitions (`ResponsiveLayoutAndFullscreenTests`) plus single-branch SwiftUI structure inspection.

---

### Bug C — Study Browser toolbar & controls overflow at narrow window widths (`760×540`)
- **File / Component:** [StudyLock/Features/Browser/StudyBrowserView.swift](../StudyLock/Features/Browser/StudyBrowserView.swift#L187-L252) (`navigationControlsRow`)
- **Root Cause:** `navigationControlsRow(includeImmersiveButton: true, includeScopeBadge: true)` places 7+ controls (Back, Forward, Reload/Stop, Address `TextField`, `Go`, `StatusBadge`, and Fullscreen toggle) in a non-wrapping `HStack`. At minimum window width (`760 px`) with the `224 px` sidebar visible (~`536 px` detail pane), buttons + badges consume ~`450 px`, crushing the URL bar or clipping controls horizontally.
- **Visual Manifestation:** Crowded/clipped buttons and illegible URL field in immersive mode and narrow windows.
- **Proposed Fix:** Separate responsive layout tiers using `ViewThatFits(in: .horizontal)` (Normal compact toolbar vs Immersive single-row wide toolbar vs two-row Immersive narrow toolbar) so Back / Forward / Reload / flexible URL field / Go never get crushed and status/fullscreen controls cleanly drop to a secondary row below threshold width.
- **Verification:** Test toolbar breakpoint helper metrics across `760`, `900`, `1180`, `1440`, and `1728 px` widths and verify manually on macOS.

---

### Bug D — Study Browser vertical compression & footer clipping at `760×540`
- **File / Component:** [StudyLock/Features/Browser/StudyBrowserView.swift](../StudyLock/Features/Browser/StudyBrowserView.swift#L16-L45), [#L67](../StudyLock/Features/Browser/StudyBrowserView.swift#L67), [#L275-L297](../StudyLock/Features/Browser/StudyBrowserView.swift#L275-L297)
- **Root Cause:**
  1. `browserContainer` sets `.frame(minHeight: 260, maxHeight: .infinity)` inside a non-scrolling outer `VStack`.
  2. `allowedWebsitesQuickBar` uses multi-line `WrappingFlowLayout`, expanding vertically when 4+ allowed sites are configured; combined with `headerSection`, `toolbarCard`, `navigationErrorBanner`, and `limitationNoticeCard`, total vertical height can exceed `540 px` and push/clip the bottom footer or compress overlays.
- **Visual Manifestation:** `limitationNoticeCard` or toolbar clipped at `760×540`; `WKWebView` starved when multiple allowed sites wrap.
- **Proposed Fix:** Keep `allowedWebsitesQuickBar` in a single-row horizontal `ScrollView(.horizontal, showsIndicators: false)` strip, reduce vertical chrome padding, set `browserContainer` minimum height to `160` with `.layoutPriority(1)`, and compact error banners in immersive mode so footer, overlays, and `WKWebView` coexist cleanly at `540 px` window height.
- **Verification:** Verify height budget arithmetic (`< 540 px` at minimum height) and manual resize testing at `760×540`.

---

### Bug E — Conflated Fullscreen Modes & Escape Key Conflicts
- **File / Component:** [StudyLock/Features/Browser/StudyBrowserView.swift](../StudyLock/Features/Browser/StudyBrowserView.swift#L48-L54), [#L138-L153](../StudyLock/Features/Browser/StudyBrowserView.swift#L138-L153), [#L405-L425](../StudyLock/Features/Browser/StudyBrowserView.swift#L405-L425); [StudyLock/App/AppCoordinator.swift](../StudyLock/App/AppCoordinator.swift#L293-L316)
- **Root Cause:**
  1. Only Browser Immersive (sidebar hiding) exists, mislabeled `"Immersive Fullscreen" / "Exit Fullscreen"`. Native macOS Window Fullscreen (`NSWindow.toggleFullScreen`) has no coordinator tracking (`isNativeFullscreen`) and no browser toolbar toggle.
  2. Escape is bound redundantly via both `.onExitCommand` AND a hidden `0×0` button with `.keyboardShortcut(.escape, modifiers: [])`, which can intercept Escape even while editing the URL address field (`isAddressBarFocused`) or conflict with macOS Native Fullscreen / HTML `<video>` fullscreen exit.
- **Visual Manifestation:** Users expecting Native macOS Fullscreen only hide the sidebar; Escape can exit immersive mode unexpectedly while focused in URL field or fight video fullscreen.
- **Proposed Fix:** Implement independent tracking for Mode A (`isBrowserImmersive`), Mode B (`isNativeFullscreen` synchronized via `NSWindow` fullscreen notifications + `NSWindow.toggleFullScreen(nil)`), and Mode C (`browserViewModel.isHTMLFullscreenActive`). Remove the hidden `.keyboardShortcut(.escape)` button and guard `.onExitCommand` so Escape first unfocuses the address bar, ignores while HTML fullscreen is active, and exits Browser Immersive without altering Native Fullscreen or `selectedSection`.
- **Verification:** Add unit tests for all independent state combinations (Normal <-> Immersive <-> Native Fullscreen <-> HTML Fullscreen + sidebar restoration).

---

### Bug F — Rigid `HStack`s overflowing narrow containers across Dashboard, Active Session, Session Setup, Settings, Completion & Allowlist Editors
- **Files / Components:**
  - [ActiveSessionView.swift](../StudyLock/Features/ActiveSession/ActiveSessionView.swift#L61-L111), [#L143-L167](../StudyLock/Features/ActiveSession/ActiveSessionView.swift#L143-L167), [#L278-L326](../StudyLock/Features/ActiveSession/ActiveSessionView.swift#L278-L326), [#L339-L386](../StudyLock/Features/ActiveSession/ActiveSessionView.swift#L339-L386): rigid header badges+CTA `HStack`, 3-column fixed `MetricTileView` `HStack`, rigid side-by-side Snapshot Apps/Websites `HStack`, non-wrapping `blockedAppEvents` & `sessionActionsCard` `HStack`s.
  - [SessionCompletionView.swift](../StudyLock/Features/ActiveSession/SessionCompletionView.swift#L61-L96): 3-column fixed `MetricTileView` `HStack` + bottom actions `HStack`; `Started` tile uses `.accent` instead of `.brand`.
  - [SessionSetupView.swift](../StudyLock/Features/SessionSetup/SessionSetupView.swift#L130-L190), [#L229-L260](../StudyLock/Features/SessionSetup/SessionSetupView.swift#L229-L260), [#L385-L470](../StudyLock/Features/SessionSetup/SessionSetupView.swift#L385-L470): rigid `headerBar`, horizontal duration preset row + custom input overflowing ~`536 px` detail width, rigid 3-button dev testing row, hardcoded `120 px` `summaryRow`, and emerald tint on primary Start button.
  - [SettingsView.swift](../StudyLock/Features/Settings/SettingsView.swift#L126-L380): multi-badge rate-limit `HStack` (`#236`), 3-button Guardian row (`#266`), Watchdog armed+remove `HStack` (`#328`), and Appearance segmented control row (`#126`) crowding narrow detail panes.
  - [AllowlistEditorComponents.swift](../StudyLock/Components/AllowlistEditorComponents.swift#L165-L185), [#L317-L338](../StudyLock/Components/AllowlistEditorComponents.swift#L317-L338): URL `TextField` + `170 px` `Picker` + `"Add Website"` button in rigid single `HStack`.
  - [DashboardView.swift](../StudyLock/Features/Dashboard/DashboardView.swift#L27-L33) & [HistoryView.swift](../StudyLock/Features/History/HistoryView.swift#L29-L60), [#L153-L176](../StudyLock/Features/History/HistoryView.swift#L153-L176): grid minimums slightly different from `ResponsiveGridMetrics` and tight bar label widths in `recentFocusChartCard`.
- **Visual Manifestation:** Clipped buttons, crushed input fields, narrow wrapped tiles, and inconsistent grids at `760×540`.
- **Proposed Fix:** Replace every rigid multi-element `HStack` with `ViewThatFits(in: .horizontal)`, `WrappingFlowLayout`, and adaptive `LazyVGrid` matching `ResponsiveGridMetrics`, preserving typography scale, margins, and brand tokens.
- **Verification:** Automated `ResponsiveLayoutAndFullscreenTests` grid & breakpoint tests + compile verification on `macos-26` CI + manual Mac 10-screenshot verification.

---

## 2. Suspected / Runtime-Only Visual Behaviors Requiring Live Mac Verification

- Exact native macOS `NavigationSplitView` traffic-light / sidebar-toggle button inset alignment against `StudyBrowserView` immersive toolbar vs native fullscreen titlebar auto-hide behavior on macOS 15/26 WindowServer.
- Actual `WKWebView` HTML5 `<video>` element fullscreen ESC key handoff order inside a live `NSWindow`.
- Live font rendering and scroll-bar track appearance across all 10 screenshots in Light Mode and Dark Mode.
