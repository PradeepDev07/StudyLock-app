# StudyLock — Manual macOS Verification Checklist

**Target Device:** Apple Silicon Mac (`MacBookAir10,1`, macOS 15.0+ / 26.6.2)  
**Artifact Source:** `StudyLock-arm64.zip` from GitHub Actions `StudyLock macOS CI`

> [!IMPORTANT]
> Automated CI verifies compilation, Swift 6 strict concurrency, unit tests (domain logic, mock workspace/provider failure injection, real `WKWebView` instantiation, real `/System/Applications` bundle scanning, and real `NSWorkspace.runningApplications` safe-list inspection), Release `arm64` build, and ad-hoc `codesign --verify --strict`.
> Physical GUI rendering, `NSOpenPanel`, live external app termination, `PresentationOptions` foreground focus, and hardware sleep/wake **must** be manually verified using this checklist.

---

## 1. Installation & Launch
- [ ] Download `StudyLock-arm64.zip` and verify SHA-256 against `StudyLock-arm64.zip.sha256`.
- [ ] Unzip and move `StudyLock.app` to `/Applications/StudyLock.app`.
- [ ] Clear Gatekeeper quarantine or approve via **System Settings > Privacy & Security > Open Anyway** (`xattr -cr /Applications/StudyLock.app`).
- [ ] Launch `StudyLock.app` and verify onboarding completes and starter environments (`Programming Study`, `Mathematics Study`, `Browser-Focused Reading`) appear.

## 2. Study Environment Configuration (Phase 3A–3C)
- [ ] Open **Environments** and create a new environment.
- [ ] Rename, edit, and duplicate an environment; verify duplicate names are rejected cleanly.
- [ ] Set a different environment as default; verify default persistence after quitting and relaunching StudyLock.
- [ ] Attempt to delete the last remaining environment and confirm deletion is prevented; delete a secondary environment with confirmation dialog.
- [ ] Open **Choose Installed...** and verify installed macOS applications load with real icons and bundle identifiers.
- [ ] Open **Browse...** (`NSOpenPanel`) and add a `.app` bundle; verify duplicate app additions are prevented.
- [ ] Temporarily move or rename a test app bundle and confirm StudyLock flags it as relocated or unavailable.
- [ ] Add websites (`developer.apple.com`, `HTTPS://GitHub.com:443/apple`, `bücher.example`) and verify normalization, subdomain policy switching (`Exact host`, `Exact + www`, `*.subdomains`), and rejection of invalid domains / IP addresses (`127.0.0.1`) / `javascript:` schemes.

## 3. Controlled Study Browser (`WKWebView`, Phase 3D)
- [ ] Open **Study Browser** and load a permitted website (e.g. `https://github.com`).
- [ ] Open several tabs with `+` / `Cmd+T`, navigate each to a different website, and switch between them; verify each retains its own URL, page, title, and Back/Forward history without reloading.
- [ ] Close an inactive tab and then the active tab; verify the previous tab becomes active. Close the last tab and verify a fresh empty tab remains.
- [ ] Verify `Cmd+L` focuses and selects the address bar, bare domains submit, search phrases use the configured provider, and a new tab focuses the address bar; verify `Cmd+T`, `Cmd+W`, `Cmd+R`, `Ctrl+Tab`, `Ctrl+Shift+Tab`, and `Cmd+Option+Left/Right` act on the browser tabs.
- [ ] Configure Google or DuckDuckGo as the environment search provider, save the environment, and verify address-bar searches use that provider while website URLs still navigate directly.
- [ ] During a locked session, type a search phrase such as `study plan` and verify the browser refuses to synthesize a search URL; type `google.com` and verify the allowlist blocks it and only the Study Browser's blocked-navigation notice is shown.
- [ ] Verify the Home control opens the configured homepage and remains unavailable when no homepage is configured.
- [ ] Verify Back, Forward, Reload, Stop, and loading progress bar work smoothly.
- [ ] Attempt to navigate to a disallowed domain (e.g. `https://youtube.com`), lookalike (`https://evilgithub.com`), IP URL (`http://127.0.0.1`), and `javascript:alert(1)`; verify the Blocked Navigation screen appears without crashing and **Return to Study** works.
- [ ] With Preview Allowlist enabled and during an active study session, repeat disallowed navigation in a second tab (including a redirect and popup link); verify every tab still enforces the preview policy or immutable session snapshot.
- [ ] Click a `target="_blank"` link on an allowed page and confirm it does not spawn an uncontrolled external popup window.

## 4. Authorization, Policies & Restriction Activation (Phase 4)
- [ ] Open **Settings & Capabilities** and verify the macOS Restriction Capabilities matrix truthfully reports:
  - `StudyLock Browser Website Allowlist`: `Supported`
  - `Unsandboxed App Guard (NSWorkspace)`: `Authorization Required` (before consent) or `Supported` (after consent)
  - `System-Wide Screen Time App Shielding`: `Unsupported`
  - `System-Wide External Website Filtering`: `Requires Entitlement`
- [ ] Attempt to start a session with **Balanced Study** before authorizing App Guard; verify authorization prompt appears and **Deny** cleanly blocks App Guard start while offering **Start Unrestricted Session** or **Browser-Focused Study**.
- [ ] Authorize App Guard, start a **Balanced Study** or **Strict Study** session, and verify:
  - Editing the source environment afterward does **not** alter the active session's snapshot rules.
  - Opening an unapproved external browser (e.g. Safari, Chrome, or Comet) triggers `NSWorkspace` App Guard termination/hiding and logs an entry under **Recent App Guard Actions**.
  - `Finder`, `Dock`, and `StudyLock` remain undisturbed.
  - In **Strict Study**, Dock and `Cmd+Tab` are hidden/disabled while StudyLock is foregrounded, and restored immediately when switching to an allowed app or ending the session.

## 5. Session Completion, Cancellation, Crash Recovery & Sleep/Wake
- [ ] Start a 10s or 30s **Dev Test** session and let it expire normally; verify restrictions deactivate and environment restores automatically regardless of which tab is selected.
- [ ] Start another session and click **Cancel Session** -> confirm cancellation; verify restrictions deactivate immediately and the session appears as `Cancelled by User` in **History**.
- [ ] Start a session, force-quit StudyLock (`kill -9 <pid>` or Activity Monitor), relaunch StudyLock, and verify the active session and supported restrictions recover accurately (or complete & clean up if the timer expired while closed).
- [ ] Start a session, close the MacBook Air lid (sleep) for 60+ seconds, wake the laptop, and verify remaining countdown time reflects real elapsed continuous uptime.
- [ ] Revoke App Guard permission in **Settings** while a session is active and verify App Guard deactivates immediately without crashing.

## 6. Phase 5 — Guardian, Recovery Key, Rate Limiting, Integrity, Audit & Watchdog
- [ ] Open **Settings > Guardian Authorization & Recovery** and complete **Set Up Guardian Protection**:
  - [ ] Verify short (< 8 char) or mismatched passwords are rejected.
  - [ ] Verify the 24-character recovery key displays once, **Copy Key** works, save-confirmation checkbox is required, and wrong recovery-key re-entry is rejected.
  - [ ] Complete setup and verify Keychain prompts (note any single ad-hoc ACL prompt on first access).
- [ ] Start a session and verify **Guardian Protected** + **Integrity Verified** badges appear on **Active Session**.
- [ ] Attempt **Cancel Session**, **Cmd+Q** quit, and **Revoke App Guard** mid-session; verify Guardian password prompt blocks all three until valid password is entered.
- [ ] Enter wrong Guardian password 3 times, then a 4th time; verify progressive 30s cooldown activates, persists across StudyLock quit/relaunch, and cannot be cleared by changing macOS wall-clock time.
- [ ] Click **Forgot Password? Use Recovery Key**, enter the saved 24-character recovery key, reset the Guardian password, and confirm the old password no longer works while the new password succeeds.
- [ ] Test **Change Password**, **Regenerate Recovery Key**, and **Remove Guardian** (confirm removal is blocked while a session is locked and succeeds when idle).
- [ ] Quit StudyLock cleanly during an active session, manually alter `durationSeconds` in `~/Library/Application Support/StudyLock/active_session.json`, relaunch StudyLock, and verify **Integrity Verification Failed** + **Uncertain** restriction recovery UI appears (without erasing session history).
- [ ] Open **Settings > View Audit Events** and verify chronological events, valid HMAC chain badge, and zero plaintext passwords, recovery keys, or URLs.
- [ ] Start a session with the preference **Keep LaunchAgent installed between sessions** off, verify `~/Library/LaunchAgents/com.studylock.watchdog.plist` is created automatically and macOS Login Items notification is transparent, `kill -9` StudyLock, confirm the watcher reopens StudyLock within a few seconds and recovers the locked session; then complete the session and verify the session-only plist, watcher, and armed flag were removed.

## 7. Phase 6 — Release Packaging, Signing, Install, Upgrade & Uninstall
- [ ] Download the release ZIP + `.sha256` (e.g. `StudyLock-<tag>-arm64.zip`) and confirm `shasum -a 256 -c` outputs `OK`.
- [ ] Verify installed bundle architecture (`lipo -archs /Applications/StudyLock.app/Contents/MacOS/StudyLock` == `arm64`) and signature (`codesign --verify --deep --strict --verbose=2 /Applications/StudyLock.app`).
- [ ] Check Gatekeeper assessment matching the release type (`spctl --assess --type execute --verbose=2 /Applications/StudyLock.app` for Notarized Developer ID builds, or Open Anyway / `xattr -cr` for Ad-hoc Testing builds).
- [ ] Verify **Settings > Recovery, Keychain & System Boundaries > Installed Build** shows the expected release version & build number.
- [ ] Perform an **Upgrade Install** over an existing Phase 5 data directory (keeping Study Environments, Session History, `security_audit.json`, and Keychain `com.studylock.app.security` entries), and verify post-upgrade launch preserves data cleanly (noting any one-time Keychain ACL prompt on ad-hoc CDHash change).
- [ ] Perform an **Uninstall Dry Run** following [UNINSTALLATION.md](UNINSTALLATION.md) (verify Watchdog LaunchAgent is removed cleanly and Step 2 leaves data while Step 3 removes Application Support + Keychain entries cleanly).

## 8. UI Refinement — Responsive Layout & Separate Browser Modes
- [ ] Resize the StudyLock window repeatedly between minimum (`760×540`), medium, large, and native macOS fullscreen sizes.
- [ ] At narrow, medium, and wide sizes, verify the sidebar header and bottom status stay fixed while navigation scrolls independently; confirm browser tab labels can truncate and the `+` action and address bar remain usable.
- [ ] Visit every sidebar navigation destination (`Dashboard`, `New Session`, `Environments`, `Presets`, `Study Browser`, `History`, `Settings`, `Active Session`) and confirm consistent leading title alignment and uninterrupted sidebar presence.
- [ ] Verify New Session, Settings, Environments, Presets, and History use centered, width-constrained content with no horizontal clipping at narrow window sizes.
- [ ] Toggle sidebar collapse and expansion manually (`Ctrl+Cmd+S` / sidebar button) and verify detail content smoothly reclaims space.
- [ ] Inspect Dashboard Statistics cards, Restriction Status card, Study Environment cards, and Saved Presets cards at narrow and wide widths for equal row heights, clean badge wrapping, zero horizontal overflow, and reachable action buttons.
- [ ] Open **Study Browser** and resize the window; confirm its normal workspace is centered at approximately 60% of the available content area on wide windows and expands on smaller windows.
- [ ] Click **Browser Fullscreen**; confirm the workspace fills the StudyLock content area while the sidebar, tabs, and navigation toolbar remain visible, then exit and confirm normal workspace sizing returns without losing page or history state.
- [ ] Enter and exit **native macOS fullscreen** separately; confirm the sidebar remains visible and the browser adjusts to the available content dimensions.
- [ ] Click **Browser Immersive**; confirm this separate mode retains its existing sidebar behavior, toolbar accessibility, page state, and allowlist enforcement.
- [ ] Navigate between permitted sites inside immersive mode and attempt a blocked site (e.g. `https://youtube.com`); confirm blocked overlay remains enforced.
- [ ] Test `Cmd+L` focuses the address bar, `Escape` exits immersive mode restoring the prior sidebar state, and `Cmd+Ctrl+F` toggles native macOS window fullscreen cleanly without conflict.
- [ ] Play HTML5 `<video>` media and trigger HTML fullscreen; verify entering/exiting HTML fullscreen preserves navigation state and allowlist enforcement (`Escape` exits video fullscreen before exiting StudyLock immersive mode).

## 9. Guardian Unlock & Post-Session App Recovery (Brave & Restricted Apps)
- [ ] Start a `Balanced Study` or `Strict Study` session with Brave Browser and another app (e.g., Slack or Discord) excluded from Allowed Applications and Guardian Protection configured.
- [ ] Confirm launching Brave Browser during the active session is blocked/terminated and logged under **Recent App Guard Actions**.
- [ ] Confirm launching the second excluded application is also blocked while the session is active.
- [ ] Click **Cancel Session**, enter the valid Guardian password, and wait until StudyLock confirms deactivation/unlock (Session Completion view / status shows Unlocked & Restrictions Inactive).
- [ ] Immediately launch **Brave Browser** from Dock, Spotlight, or `/Applications/Brave Browser.app`.
- [ ] Immediately launch the second previously blocked application.
- [ ] Confirm neither Brave Browser nor the second application is terminated or hidden after unlocking.
- [ ] Inspect Unified Logs (`log show --predicate 'subsystem == "com.studylock.app" && category != ""' --last 5m | grep UnlockTrace`) to verify `op=appGuardDeactivate result=deactivated` precedes `op=sessionUnlocked` (and zero plaintext passwords appear).
- [ ] Repeat the unlock -> Brave launch sequence across multiple consecutive sessions (`Session 1 -> Guardian Unlock -> Brave Launch -> Session 2 -> Guardian Unlock -> Brave Launch`).
- [ ] Run a session (the LaunchAgent arms automatically), unlock with the Guardian password, confirm force-quit protection disarms (`watchdog_armed.flag` removed) and launching Brave does not relaunch restrictions.
- [ ] Quit and relaunch StudyLock after unlocking and confirm restrictions do not re-engage on startup.
- [ ] Start a brand-new active session afterward and confirm Brave Browser blocking works strictly again while active.

## 10. Brand Identity, Logo & Adaptive Light/Dark Theme
- [ ] Inspect the StudyLock macOS Dock icon, Finder icon, and About dialog icon for the crisp charcoal-and-ivory book with warm orange `#FF7900` lock and bookmark.
- [ ] Switch **Settings -> Appearance** between **System**, **Light**, and **Dark** and confirm every open view transitions immediately without restarting the app.
- [ ] Toggle **macOS System Settings -> Appearance** between Light and Dark while StudyLock is set to **System** and confirm live adaptation.
- [ ] Relaunch StudyLock after selecting **Light** and after selecting **Dark** to confirm the saved theme restores immediately on startup.
- [ ] Verify Light Mode surfaces (`#F5F3EE` ivory canvas, `#FFFFFF` primary cards, `#252832` charcoal text) and Dark Mode surfaces (`#191B20` dark charcoal canvas, `#252832` primary cards, `#F5F3EE` ivory text) across Dashboard, Environments, Presets, Session Setup, Active Session, Study Browser, History (including Recent Session Focus chart), Onboarding, and Settings.
- [ ] Open sheets/dialogs (`Edit Environment`, `Set Up Guardian`, `Change Password`, `Remove Guardian`, `Security Audit Events`, `Guardian Auth Prompt`) in both Light Mode and Dark Mode and verify cohesive background surfaces, orange accent controls, and readable labels.
- [ ] Hover, press, focus (`Cmd+L` in Study Browser URL field), and disable primary/secondary/destructive buttons across Light and Dark modes to verify hover (`#E86D00`), pressed (`#D85F00`), selected orange outline, and focus ring feedback.
- [ ] Browse a light-themed website and a dark-themed website inside **Study Browser**; verify the StudyLock chrome adapts cleanly while webpage rendering inside `WKWebView` remains unmodified.
- [ ] Enable macOS **Increase Contrast** and **VoiceOver** across main views and sheets to verify text legibility and accessible controls.

## 11. Guard Cleanup Recovery & Windowed Browser Regression
- [ ] Run several normal study-session start/end cycles. Confirm app monitoring stops, foreground presentation options return to their prior usable state, and the session unlocks only after cleanup is verified.
- [ ] If cleanup fails naturally, confirm the recovery notice names the remaining component, the session remains locked, and **Retry Cleanup** is available. Retry only after resolving the reported failure; do not force-quit or leave the Mac unattended while restrictions are active.
- [ ] Launch Study Browser in a normal, windowed StudyLock window without first entering fullscreen. Confirm the web content area has nonzero size and the address bar loads `google.com`, `github.com`, `apple.com`, and `developer.apple.com`.
- [ ] Reload and use Back/Forward, then enter and exit native macOS fullscreen and Browser Immersive. Confirm the same page and browser history remain usable after each transition.
- [ ] Navigate to Dashboard and back to Study Browser. Confirm navigation still works and no duplicate browser window/view appears.
- [ ] With Preview Allowlist off, verify unrestricted idle browsing. With Preview Allowlist on, verify an unlisted site is blocked. During an active session, verify only the session snapshot controls navigation and remains enforced across sidebar and fullscreen transitions.

## 12. Browser V2.2 Workspace Acceptance
1. [ ] Open StudyLock in a normal window.
2. [ ] Navigate to Study Browser.
3. [ ] Verify the application sidebar is fully visible.
4. [ ] Create three tabs.
5. [ ] Open GitHub in the first tab, Apple Developer in the second, and Google in the third.
6. [ ] Switch between tabs and verify each page and its navigation state are retained.
7. [ ] Navigate backward and forward.
8. [ ] Edit the address bar, submit a bare domain, and submit a search phrase.
9. [ ] Close individual tabs, including a background tab while another page is loading.
10. [ ] Collapse and expand the application sidebar without losing the selected destination.
11. [ ] Resize the window to a narrow supported size and confirm tabs scroll while essential toolbar controls remain visible.
12. [ ] Enter macOS fullscreen.
13. [ ] Verify all browser controls remain accessible in fullscreen.
14. [ ] Start an active study session with an allowlist.
15. [ ] Verify every tab enforces the installed allowlist.
16. [ ] Attempt blocked navigation in a background tab.
17. [ ] Switch to the background tab and verify its blocked state remains enforced.
18. [ ] End the active session.
19. [ ] Verify restriction teardown and browser cleanup/recovery behavior.
20. [ ] Close the last tab and verify a usable new-tab page remains.

### Tab favicon checks
- [ ] Load a page with a same-origin `rel="icon"` resource and verify its favicon appears on that tab.
- [ ] Load a page without an available same-origin favicon and verify the globe fallback appears.
- [ ] Load a page whose icon is cross-origin or redirects; verify the request is not followed and the globe fallback remains.
- [ ] Navigate to another page while the favicon is pending and verify a stale icon does not replace the new page's icon.

## 13. Browser V2.2 Verification Record

**Recorded:** 2026-12-03
**Environment:** Linux x86_64 workspace; not a macOS host.

- [x] Source review confirmed the sidebar uses an independently scrolling navigation list between a fixed header and footer. No physical screenshot files were available in the workspace for comparison.

- [x] `git diff --check` passed.
- [ ] macOS XCTest suite: **not run** (`xcodebuild` unavailable on this host).
- [ ] Debug build: **not run** (`xcodebuild` unavailable on this host).
- [ ] Release arm64 build and packaging: **not run** (`xcodebuild` and `xcodegen` unavailable on this host).
- [ ] Physical Mac window checks at 900 × 650, 1100 × 750, 1440 × 900, and fullscreen: **not performed**.
- [ ] Physical Mac sidebar, toolbar, favicon, tab-state, keyboard shortcut, and active-session regression checks: **not performed**.

Do not treat unchecked UI or build items above as passed. Complete them on a physical Mac before accepting or packaging this change.

---

## Verification Scope Separation
- **Automated CI Verification:** `xcodegen generate`, Swift 6 strict concurrency compilation, unit tests using `InMemoryKeychainStore`, `MockLaunchctlController`, `MockClockSource`, `MockWorkspaceController`, plus real `WKWebView` / `/System/Applications` / `NSWorkspace.runningApplications` checks.
- **Not Verified by CI (Manual Mac Only):** Live Legacy Keychain ACL dialogs across ad-hoc rebuilds, live `launchctl` `PathState` relaunch on `kill -9`, live `NSOpenPanel`, physical MacBook Air M1 sleep/wake, and live external browser termination.

## 14. Browser Workspace & Constrained Section Layout
- [ ] On a physical Mac, open StudyLock normally and verify the Study Browser workspace uses approximately 60% of the content area (after the sidebar and window chrome), with tabs and browser controls visible.
- [ ] Use **Browser Fullscreen** and verify it fills only the StudyLock content area; the application sidebar, browser tabs, and navigation toolbar remain visible.
- [ ] Exit Browser Fullscreen and verify normal workspace sizing returns with the current URL, all tabs, WebView instances, and navigation histories intact.
- [ ] Enter native macOS fullscreen separately; verify the app shell adapts and Browser Fullscreen state does not toggle.
- [ ] Resize to medium and narrow windows; verify the browser, address bar, tab overflow, New Session form, and Settings remain usable without clipped controls.
- [ ] Verify Environments, Presets, and History are centered and constrained, while Dashboard retains its dashboard-specific layout.
- [ ] Start an active session, repeat Browser Fullscreen transitions, and verify every tab continues to enforce the active session snapshot and Preview Allowlist cannot override it.

**Physical Mac verification status:** Pending; this checklist has not been executed on physical macOS hardware.
