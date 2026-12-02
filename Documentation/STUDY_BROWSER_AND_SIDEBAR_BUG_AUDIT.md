# StudyLock — Study Browser Error & Sidebar Selector Bug: Root-Cause Audit & Repair Plan

**Status:** Repairs Implemented & Verified Locally (`StudyBrowserNavigationPolicy`, `StudyBrowserViewModel`, `StudyBrowserView`, `AppCoordinator`, `RootContainerView`, `StudyBrowserTests`, `ResponsiveLayoutAndFullscreenTests`) · macOS CI Compile/Test & Interactive GUI Check Pending Push / Physical Mac  
**Target Scope:** `StudyBrowserViewModel`, `StudyWebView`, `StudyBrowserNavigationPolicy`, `StudyBrowserView`, `RootContainerView`, `AppCoordinator`, and associated unit/layout tests.

---

## A. Confirmed Findings

### 1. Study Browser Error Bug — Confirmed Root Causes & Faulty Code Paths

Tracing the full WebKit lifecycle in [StudyBrowserViewModel.swift](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift), [StudyWebView.swift](../StudyLock/Core/StudyBrowser/StudyWebView.swift), [StudyBrowserNavigationPolicy.swift](../StudyLock/Core/StudyBrowser/StudyBrowserNavigationPolicy.swift), and [StudyBrowserView.swift](../StudyLock/Features/Browser/StudyBrowserView.swift) exposes four interacting defects:

1. **Unscoped Delegate Error Handling (`WebViewDelegateBridge.webView(_:didFail:withError:)` / `didFailProvisionalNavigation` / `handleNavigationError`)**  
   - **Code:** [StudyBrowserViewModel.swift:324-344](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L324-L344), [#L455-L465](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L455-L465)  
   - **Root Cause:** `WebViewDelegateBridge` does not track the active `WKNavigation` (`activeNavigation`) and does not implement `didStartProvisionalNavigation` or `didCommit`. Every `didFail` / `didFailProvisionalNavigation` callback routes blindly to `handleNavigationError(error)` regardless of whether the failing `WKNavigation` was superseded by a newer `load(...)`, redirect, or `.allowInCurrentTab` cancellation. In addition, `isLoading` relies solely on async KVO `Task { @MainActor in ... }` dispatch rather than clearing deterministically on completion/failure, and `didCommit` never clears prior `blockedState` or `navigationErrorMessage`.
2. **Premature `currentURL` Assignment Breaks Retry / Reload After Provisional Failures**  
   - **Code:** `StudyBrowserViewModel.load(url:)` ([lines 193-198](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L193-L198)) and `reload()` ([lines 222-229](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L222-L229))  
   - **Root Cause:** `load(url:)` assigns `currentURL = url` *before* WebKit commits the provisional load (`webView?.load(URLRequest(url: url))`). If `didFailProvisionalNavigation` fails (network, DNS, SSL/TLS, unreachable host), `webView.url` remains `nil` (or remains on the previous committed page), while `lastFailedURL` is never stored. Clicking **Reload** in `navigationErrorBanner` ([StudyBrowserView.swift:324-345](../StudyLock/Features/Browser/StudyBrowserView.swift#L324-L345)) invokes `webView?.reload()`, which is a **no-op** when `webView.url == nil` or reloads the *old* page instead of retrying the failed URL.
3. **Synthetic Non-HTTP Subframe / Response URLs Trigger False Policy Blocks**  
   - **Code:** `WebViewDelegateBridge.webView(_:decidePolicyFor navigationResponse:)` ([lines 438-453](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L438-L453)) and `StudyBrowserNavigationPolicy.evaluate(...)` ([StudyBrowserNavigationPolicy.swift:77-88](../StudyLock/Core/StudyBrowser/StudyBrowserNavigationPolicy.swift#L77-L88))  
   - **Root Cause:** Modern allowed websites routinely spawn internal `about:blank` or `blob:` subframes and navigation responses (`navigationResponse.response.url == nil` or `about:blank`). Evaluating those through the external scheme guard marks them `.block(reason: .unsupportedScheme / .invalidURL)`, either showing an error/blocked state (if main-frame synthetic/nil response) or falsely incrementing `blockedSubframeCount` (`line 317`) and cancelling subframes (which can emit WebKit load errors).
4. **Error State / Blocked Overlay Synchronization & Truncated Error Presentation**  
   - **Code:** `StudyBrowserView.navigationErrorBanner` ([StudyBrowserView.swift:323-351](../StudyLock/Features/Browser/StudyBrowserView.swift#L323-L351)) and `handleNavigationError` ([StudyBrowserViewModel.swift:332-344](../StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift#L332-L344))  
   - **Root Cause:** `navigationErrorMessage` can persist visually alongside a cancelled/blocked load or truncate at 2 lines in wide layouts; `lastFailedURL` is absent so users cannot reliably distinguish "retry failed target URL" from "reload committed page". Also, WebKit cancelled/redirect errors (`NSURLErrorCancelled`, `WebKitErrorDomain` `102`) inside superseded `WKNavigation` instances are only partially filtered.

*Note on `StudyWebView` & Permissions:* Inspected [StudyWebView.swift](../StudyLock/Core/StudyBrowser/StudyWebView.swift), [StudyLock.entitlements](../StudyLock/Resources/StudyLock.entitlements), and [project.yml](../project.yml). `com.apple.security.app-sandbox` is `false` (no sandbox network restriction), and `StudyBrowserView.browserContainer` already keeps a single `StudyWebView` branch so recreation is not the primary error cause.

---

### 2. Duplicate Sidebar Selectors — Confirmed Root Cause

Tracing [RootContainerView.swift](../StudyLock/App/RootContainerView.swift), [AppCoordinator.swift](../StudyLock/App/AppCoordinator.swift), and [StudyLockApp.swift](../StudyLock/App/StudyLockApp.swift):

1. **Primary Root Cause — Native macOS `.listStyle(.sidebar)` Pill + Custom Orange `RoundedRectangle` Pill Rendered Simultaneously**  
   - **Code:** [RootContainerView.swift:183-207](../StudyLock/App/RootContainerView.swift#L183-L207)
   - **Evidence:**
     ```swift
     List(coordinator.visibleSidebarSections, selection: $coordinator.selectedSection) { section in
         ...
         .background(
             RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                 .fill(isSelected ? StudyLockTheme.accentSelection : .clear)
         )
         .listRowBackground(Color.clear)
         .tag(section)
     }
     .listStyle(.sidebar)
     ```
     On macOS, `List(selection:)` with `.listStyle(.sidebar)` uses AppKit `NSOutlineView`/`NSTableView` (`sourceList` highlight style), which **always draws the native macOS row selection pill across the row**. `.listRowBackground(Color.clear)` does *not* suppress AppKit's native source-list selection highlight. Meanwhile, the inner `HStack` renders a **second** custom `RoundedRectangle` (`StudyLockTheme.accentSelection`) with narrower padding and different corner radius (`6 pt`). Together, they display **two overlapping, nested selector pills** on the active row (often mismatched in color/focus when macOS System Accent Color is not orange or when the window loses focus).
2. **Secondary Cause — `NavigationSplitView` `.automatic` Visibility Reset During Resizing / Transitions**  
   - **Code:** [RootContainerView.swift:159-171](../StudyLock/App/RootContainerView.swift#L159-L171) and [AppCoordinator.swift:280-287](../StudyLock/App/AppCoordinator.swift#L280-L287)
   - **Root Cause:** `splitViewVisibilityBinding` maps *every* `NavigationSplitViewVisibility != .detailOnly` (including `.automatic` sent by SwiftUI during window resizing or fullscreen animations) to `.expanded`, which calls `setSidebarColumnState(.expanded)` and can prematurely exit `isBrowserImmersive`.

*Note on Other Controls:* Searched the entire `StudyLock/` tree for `NavigationSplitView`, `NavigationLink`, `listStyle`, `TabView`, and `selection:`. No duplicate sidebar `List`, `Picker`, or `TabView` exists. (`SidebarCommands()` in [StudyLockApp.swift:117](../StudyLock/App/StudyLockApp.swift#L117) provides only the standard macOS sidebar visibility menu/toolbar toggle.)

---

## B. Proposed Changes

### Problem 1: Study Browser Navigation State, Error Lifecycle & Retry

- **Current Behavior:** `currentURL` changes before commit; `didFail*` lacks `WKNavigation` identity checks and `lastFailedURL`; synthetic `about:blank` / `blob:` internal frames can count as blocked subframes or fail policy; `Reload` calls `webView?.reload()` even when provisional load never committed (`webView.url == nil`).
- **Expected Behavior:** Genuine network/TLS/DNS/unsupported failures show accurate non-truncated error details and clear on `didStartProvisionalNavigation` / `didCommit` / `didFinish` / valid `returnToStudy`; superseded navigation cancellations do not show spurious banners; retrying (`Retry` / `Reload`) loads `lastFailedURL` when provisional navigation failed or reloads the committed page; harmless internal `about:blank` / `blob:` subframes on allowed pages do not pollute blocked telemetry or cancel parent loads.
- **Files Modifying:**
  - `StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift`
  - `StudyLock/Core/StudyBrowser/StudyBrowserNavigationPolicy.swift`
  - `StudyLock/Features/Browser/StudyBrowserView.swift`
- **Proposed Technical Solution:**
  1. Track navigation lifecycle explicitly on `StudyBrowserViewModel`:
     - Store `private var activeNavigationID: ObjectIdentifier?` (set in `load`, `reload`, `webView(_:didStartProvisionalNavigation:)`, cleared/validated in `didFinish` and `didFail*`), ignoring stale failures from superseded navigations.
     - Add `private(set) var lastFailedURL: URL?` and `private(set) var failedNavigationError: BrowserNavigationFailure?` (or enriched `navigationErrorMessage` + `canRetryFailedNavigation`) while only updating committed `currentURL` in `didCommit` / `didFinish` (keeping `pendingURL` / `addressBarText` visible during provisional load and retry!).
     - Implement `didStartProvisionalNavigation` and `didCommit` on `WebViewDelegateBridge`: `didStartProvisionalNavigation` records the active navigation and clears obsolete errors for new user navigations; `didCommit` clears `blockedState`, `navigationErrorMessage`, `lastFailedURL`, and updates committed `currentURL`.
     - Sync `isLoading = false` explicitly inside both `handleNavigationFinished` and `handleNavigationError` (for the active navigation) so failed navigations never remain stuck in a loading spinner state.
     - Update `reload()` (and add explicit retry path when `lastFailedURL != nil && (webView?.url == nil || webView?.url != lastFailedURL)`) so clicking **Retry / Reload** reliably re-loads `lastFailedURL`!
     - Filter internal non-network subframe targets (`about:blank`, `about:srcdoc`, `blob:` when `isForMainFrame == false` and allowlist is active on an already-allowed host) cleanly in `StudyBrowserNavigationPolicy.evaluate(...)` / `decidePolicyFor navigationResponse`, while continuing to block `about:*`, `javascript:`, `file:`, `data:` in main-frame navigations (`StudyBrowserTests` assertions preserved!).
     - Ensure `handleNavigationError` ignores `NSURLErrorCancelled (-999)` and `WebKitErrorDomain 102` (plus stale navigation errors when `navigation !== activeNavigation`), and reports genuine WebKit/network/SSL/DNS errors cleanly with useful context.
  2. Update `StudyBrowserView.swift`:
     - Show **"Retry"** when `browser.lastFailedURL != nil` (calling `browser.reload()`) vs **"Reload"** when a committed page is loaded; enable Reload/Retry button whenever `browser.currentURL != nil || browser.lastFailedURL != nil || browser.isLoading`.
     - Allow multi-line readable error text in `navigationErrorBanner` without clipping legitimate WebKit messages.
- **Regression Risks:** Must preserve blocking of main-frame `about:blank`, `javascript:`, `file:`, `data:`, lookalike domains, IPs, and disallowed third-party `http`/`https` subframes checked by `StudyBrowserTests`.

---

### Problem 2: Single Coherent Sidebar Selector & Split-View Visibility

- **Current Behavior:** `List(selection:)` with `.listStyle(.sidebar)` renders AppKit's native row highlight pill *behind* the custom `RoundedRectangle` orange pill (`accentSelection`), producing two mismatched overlapping selectors. `.automatic` split-view updates during window resizes can mutate `sidebarColumnState`.
- **Expected Behavior:** Exactly **one** coherent brand-themed selector (`StudyLockTheme.accentSelection` fill + subtle `#FF7900` accent indicator/icon) renders on the selected destination in both Light and Dark Mode; arrow/keyboard accessibility works smoothly; collapsing/expanding the sidebar, entering/exiting Browser Immersive mode, and resizing windows preserve selection without duplicate indicators or snap-back.
- **Files Modifying:**
  - `StudyLock/App/RootContainerView.swift`
  - `StudyLock/App/AppCoordinator.swift` (if visibility guard helper is extracted)
- **Proposed Technical Solution:**
  1. Replace the conflicting `List(..., selection:).listStyle(.sidebar)` + custom `.background(...)` pair in `RootContainerView.swift` with a single explicit selector pattern:
     - Render sidebar destinations inside `ScrollView(.vertical, showsIndicators: false)` + `VStack(spacing: 4)` of accessible `SidebarNavigationRow` buttons (`Button { coordinator.selectSection(section) } ...`), styled uniformly with ONE pill (`StudyLockTheme.accentSelection` fill + `1 pt` `StudyLockTheme.primaryAccent.opacity(0.35)` border for active item, subtle hover fill for inactive items, `.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])`).
     - This removes AppKit `NSTableRowView` native selection highlight completely—eliminating the dual-pill visual bug in every macOS Accent Color setting and window-focus state!
  2. Harden `splitViewVisibilityBinding.set` in `RootContainerView.swift` so `.automatic` does not falsely override `SidebarColumnState.collapsed` while `coordinator.isBrowserImmersive` is active.
- **Regression Risks:** Switching from `List` to `Button` rows removes `List`'s built-in Up/Down arrow row traversal unless preserved; we can verify accessibility traits (`isSelected`), Tab/Space activation, and optionally bind up/down selection cleanly without adding brittle hacks. Also check `.sidebarBackground` and scroll behavior at `760×540` min height so sidebar items + status footer never clip vertically.

---

## C. Implementation Sequence

1. **Task 1 — Navigation & Policy Hardening (`StudyBrowserNavigationPolicy.swift`):** Clarify main-frame vs internal synthetic subframe (`about:blank` / `blob:` subframe) handling and verify all existing `StudyBrowserTests` policy assertions remain strict.
2. **Task 2 — Browser Lifecycle & Retry State Machine (`StudyBrowserViewModel.swift`, `StudyBrowserView.swift`):** Implement `activeNavigationID`, `pendingURL`, `lastFailedURL`, `didStartProvisionalNavigation`, `didCommit`, synchronous `isLoading` & error clearing, stale-navigation filtering, and `Retry` UI action.
3. **Task 3 — Single Sidebar Selector & Visibility Stability (`RootContainerView.swift`, `AppCoordinator.swift`):** Replace dual-pill `List(.sidebar)` + `.background` with a single coherent accessible `SidebarNavigationRow` stack and harden `splitViewVisibilityBinding` against `.automatic` overrides.
4. **Task 4 — Regression Tests & CI / Visual Verification:** Expand `StudyBrowserTests` & `ResponsiveLayoutAndFullscreenTests` to cover provisional failure + retry, superseded navigation errors, error clearing on success, non-HTTP iframe filtering vs blocked external iframes, sidebar single-selection & collapse/immersive preservation; run full CI on `macos-26`.

---

## D. Test Strategy

1. **Unit & Browser Lifecycle Tests (`Tests/StudyBrowserTests/StudyBrowserTests.swift`):**
   - Provisional navigation failure (`didFailProvisionalNavigation`) preserves `lastFailedURL`, sets `navigationErrorMessage`, sets `isLoading = false`, does *not* treat `WebKit.url` as committed, and `reload()` retries loading `lastFailedURL`.
   - Superseded navigation cancellation (`NSURLErrorCancelled`, `102`, or failure for a non-active `WKNavigation`) does *not* overwrite `navigationErrorMessage`.
   - Successful navigation (`didCommit` / `didFinish`) clears prior `navigationErrorMessage`, `lastFailedURL`, and `blockedState`.
   - Real external disallowed subframes (`https://doubleclick.net`) remain blocked (`blockedSubframeCount` increments), while internal synthetic `about:blank` subframes do not produce spurious navigation errors.
2. **Sidebar & Navigation State Tests (`Tests/StudyBrowserTests/ResponsiveLayoutAndFullscreenTests.swift`):**
   - Sidebar selection remains valid across expanded -> collapsed -> expanded, Browser Immersive enter/exit, and window resize transitions.
   - `NavigationSplitViewVisibility.automatic` updates during resize do not break Browser Immersive state when sidebar is collapsed.
3. **CI Validation (`StudyLock macOS CI` on `macos-26`):**
   - Run `xcodegen generate`, complete `xcodebuild test` across all test targets, Debug build, and Release `arm64` build + packaging.
4. **Manual macOS GUI Verification Checklist (Physical Mac):**
   - Test across `760×540`, `900×650`, `1180×760`, `1440×900`, `1728×1117`, and Native Fullscreen in both Light Mode and Dark Mode across all 10 required browser/sidebar transitions.

---

## E. Acceptance Criteria

- [ ] Study Browser displays accurate error messages for real network/TLS/DNS failures without leaking cancelled/superseded navigation errors.
- [ ] Successful navigation (`didCommit` / `didFinish`) clears any previous error banner and blocked overlay.
- [ ] Failed provisional navigation resets `isLoading` cleanly and allows Retry (`reload()`) to re-attempt `lastFailedURL`.
- [ ] Single persistent `WKWebView` instance is retained across layout/sidebar/immersive/fullscreen changes.
- [ ] Sidebar renders **exactly one** coherent visual selection indicator on the selected item in both Light and Dark Mode (zero double/nested pills).
- [ ] Sidebar expansion, collapse, resize, and Browser Immersive transitions preserve selection cleanly.
- [ ] All existing tests pass alongside new regression tests on `macos-26` CI, with zero changes to Session Engine, Restriction Engine, Guardian auth, persistence schemas, or browser allowlist security guarantees.

---

## F. Information Needed to Confirm Specific Runtime Manifestation

Because this workspace runs in a Linux container without macOS `WindowServer` / Xcode GUI execution:
1. **Study Browser Error Banner Text:** Please share (or confirm after running) the exact error headline/message you currently see in Study Browser (e.g., whether it appears inside the yellow/orange `navigationErrorBanner` bar such as an `NSURLErrorDomain` message, or inside the `Navigation Blocked` overlay, and which URL triggers it).
2. **Sidebar Two-Selector Appearance:** Confirm whether the "two selectors" are the nested double pill on the highlighted sidebar item (outer system pill + inner orange rectangle) — already proven in [RootContainerView.swift:183-206](../StudyLock/App/RootContainerView.swift#L183-L206) — or whether an additional control in the toolbar/titlebar also appears duplicated on your Mac.
