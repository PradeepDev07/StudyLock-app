# StudyLock — Official macOS API & Entitlement Research

**Research Date:** December 1, 2026  
**Target Platform:** Native macOS 15.0+ (`arm64`, Apple Silicon), Swift 6.0, SwiftUI + AppKit + WebKit + SwiftData  
**Build & Signing Context:** `XcodeGen` + `xcodebuild` on GitHub Actions `macos-26` (`Xcode 26.6`, macOS SDK `26.5`), manual ad-hoc signing (`CODE_SIGN_IDENTITY = "-"`, `ENABLE_HARDENED_RUNTIME = NO`), App Sandbox disabled (`com.apple.security.app-sandbox = false`).

---

## 1. Summary of Research Questions & Verified Answers

| # | Research Question | Verified Answer (Primary Source: Apple Developer Documentation) |
|---|---|---|
| 1 | Which restriction APIs can StudyLock actually use on native macOS 15+? | **`WebKit`** (`WKWebView`, `WKNavigationDelegate`, `WKUIDelegate`), **`AppKit` `NSWorkspace` + `NSRunningApplication`** (unsandboxed), **`NSApplication.PresentationOptions`**, and **`NSApplicationDelegate.applicationShouldTerminate`**. |
| 2 | Is `FamilyControls` individual authorization available for this app and platform? | **No.** `FamilyControls` is documented for iOS 15.0+, iPadOS 15.0+, and Mac Catalyst 15.0+—**not native macOS**. Specifically, `AuthorizationCenter.requestAuthorization(for:)` (`.individual` / `.child`) is **iOS 16.0+ / iPadOS 16.0+ only**. |
| 3 | Can StudyLock shield selected applications on the user's Mac using Screen Time APIs? | **No.** `ManagedSettings`, `ManagedSettingsStore`, and `ShieldSettings` are **iOS 15.0+ / iPadOS 15.0+ / Mac Catalyst 15.0+ only** (not available on native macOS desktop targets). Instead, StudyLock uses unsandboxed `NSWorkspace` app monitoring + `NSRunningApplication.terminate()` / `hide()` (reactive enforcement). |
| 4 | Can selected websites be shielded outside StudyLock's built-in browser? | **Not without a System Extension or MDM.** `ManagedSettings.WebContentSettings` is unavailable on native macOS, and `NEFilterDataProvider` (`NetworkExtension`) requires System Extension entitlements, paid Apple Developer Program enrollment, provisioning profiles, and explicit Apple approval. |
| 5 | Are there APIs that only work with Family Sharing / parental-control authorization? | **Yes.** `ScreenTime.framework` (`STScreenTimeConfigurationObserver` / `STWebpageController`, macOS 11.0+) exposes read-only `enforcesChildRestrictions` and browser usage reporting tied to Apple Family Sharing / Screen Time settings—it does not allow an app to impose new system-wide restrictions. |
| 6 | What entitlements are required for Apple's restricted frameworks? | `com.apple.developer.family-controls` (Family Controls), `com.apple.developer.system-extension.install` + `com.apple.developer.networking.networkextension` (NetworkExtension), `com.apple.developer.endpoint-security.client` (EndpointSecurity). |
| 7 | Can those entitlements be obtained in the current CI build & distribution setup? | **No.** They require a paid Apple Developer Program membership ($99/yr), App ID + provisioning profile generation, and explicit Apple distribution approval. Ad-hoc signed CI builds (`CODE_SIGN_IDENTITY = "-"`) cannot embed restricted provisioning-profile entitlements and would be rejected by `amfid`/`sysextd`. |
| 8 | What APIs are available to a normal personal unsandboxed macOS application? | `WKWebView` policy delegates, `NSWorkspace` launch/activation observers, `NSRunningApplication.terminate()` / `forceTerminate()` / `hide()`, `NSApplication.PresentationOptions`, `NSOpenPanel` + `Bundle` metadata, `FileManager` atomic persistence, `ProcessInfo`, and `NSApplicationDelegate` quit interception. |
| 9 | Which restrictions require Apple approval, special entitlement, or MDM? | System-wide Screen Time shielding (`FamilyControls`/`ManagedSettings`), system-wide packet/DNS/content filtering (`NEFilterDataProvider`), kernel/process execution blocking (`EndpointSecurity`), and system-wide app allowlisting/kiosk profiles (`MDM` configuration profiles). |
| 10 | What happens if authorization is revoked? | For StudyLock's in-app App Guard authorization, revocation transitions `RestrictionAuthorizationManager` to `.revoked` / `.denied`, triggers idempotent `RestrictionEngine` deactivation of App Guard (or prevents restricted session start), updates capability & restriction status UI immediately, and surfaces the state change without crashing. |
| 11 | What happens when restrictions are activated and the app crashes? | `WKWebView` and `NSWorkspace` observers end immediately with the process (the user is never stuck with a permanent OS-level lock from an in-process observer). However, `restriction_state.json` + `active_session.json` remain on disk; on relaunch, StudyLock reconciles persisted session and restriction states, re-engaging restrictions if the session is still active or clearing stale state if expired. |
| 12 | Can restrictions be reliably cleared? | **Yes.** Because StudyLock's real macOS restrictions are in-process (`NSWorkspace` observer stop, `NSApplication.shared.presentationOptions = []`, `WKWebView` policy reset, and clearing `restriction_state.json`), deactivation is deterministic, local, and idempotent. |
| 13 | What limitations apply to a normal administrator account? | An administrator user (`80(admin)`) can always run `kill -9`, Activity Monitor Force Quit, `sudo`, unload LaunchAgents, edit Application Support files, or switch browsers unless StudyLock is run inside a separate **Standard (non-admin) macOS account** paired with admin-managed **System Settings > Screen Time** or MDM. |
| 14 | Can restrictions be bypassed by switching browsers, using Terminal, changing accounts, or force-quitting? | **Partially.** Switching to an external browser (Safari, Chrome, Firefox, Arc, Brave, Edge, Comet) is detected and terminated/hidden by the unsandboxed `NSWorkspace` App Guard when active; however, Terminal commands (`kill -9`, CLI `curl`), Force Quit (`Cmd+Opt+Esc` while StudyLock is not foreground), and Fast User Switching **cannot** be blocked by a normal user-space app on an admin account. StudyLock documents these boundaries honestly. |

---

## 2. Official Apple Documentation Evidence

Queried directly from Apple Developer Documentation (`developer.apple.com/tutorials/data/documentation/*.json`):

- **`FamilyControls`** (`familycontrols.json`): Platforms: `iOS 15.0+`, `iPadOS 15.0+`, `Mac Catalyst 15.0+`. Abstract: *"Authorize your app to provide parental controls on a device."*
- **`AuthorizationCenter.requestAuthorization(for:)`** (`familycontrols/authorizationcenter/requestauthorization(for:).json`): Platforms: `iOS 16.0+`, `iPadOS 16.0+`. Abstract: *"Requests authorization to provide parental controls for a child or individual."*
- **`ManagedSettings` / `ManagedSettingsStore` / `ShieldSettings` / `WebContentSettings`**: Platforms: `iOS 15.0+`, `iPadOS 15.0+`, `Mac Catalyst 15.0+` (`ManagedSettingsStore` also lists `tvOS 26.0`). Native `macOS` is **absent**.
- **`DeviceActivity`**: Platforms: `iOS 15.0+`, `iPadOS 15.0+`, `Mac Catalyst 15.0+`. Native `macOS` is **absent**.
- **`ScreenTime` (`STWebpageController`, `STScreenTimeConfigurationObserver`)**: Platforms: `iOS 14.0+`, `iPadOS 14.0+`, `Mac Catalyst 14.0+`, `macOS 11.0+`. Abstract: *"Share and manage web-usage data, and observe changes made by a parent or guardian."*
- **`AppKit.NSRunningApplication.terminate()` / `forceTerminate()`**: Platforms: `macOS 10.6+`. Requires `com.apple.security.app-sandbox = false` to terminate other user GUI apps.
- **`AppKit.NSApplication.PresentationOptions`**: Platforms: `macOS 10.6+`. `.disableProcessSwitching` and `.disableForceQuit` require `.hideDock` or `.autoHideDock` and apply only while the app is foregrounded.
- **`WebKit.WKWebView` / `WKNavigationDelegate` / `WKUIDelegate` / `WKContentRuleListStore`**: Platforms: `macOS 10.10+` (`WKContentRuleListStore` `macOS 10.13+`).

---

## 3. Architectural Policy Derived From Research

1. **No Fake Restrictions or Unavailable Links:** StudyLock does not link `FamilyControls`, `ManagedSettings`, or `DeviceActivity`, and does not simulate Screen Time shielding.
2. **Honest Capability Classification:** Every capability is inspected dynamically at runtime via `RestrictionCapabilityInspector`:
   - **Controlled Browser Website Allowlist (`WKWebView`):** `.supported`
   - **Session-Based Activation/Deactivation & Crash Recovery:** `.supported`
   - **Foreground Kiosk Presentation (`NSApplication.PresentationOptions`):** `.supported` (documented as foreground-only)
   - **Unsandboxed App Guard (`NSWorkspace` + `NSRunningApplication`):** `.supported` / `.requiresAuthorization` when unsandboxed (`com.apple.security.app-sandbox = false`), `.requiresEntitlement` if ever run sandboxed
   - **System-Wide Application Shielding (`ManagedSettings` / `FamilyControls`):** `.unsupported` on native macOS + requires Apple distribution entitlement
   - **System-Wide External Website Filtering (`NetworkExtension` / `ManagedSettings`):** `.requiresEntitlement` (requires Apple-approved System Extension + paid Developer account)
3. **Strongest Practical Native Stack:** Combine **StudyLock `WKWebView` Controlled Browser** + **Unsandboxed `NSWorkspace` App Guard** + **Foreground `PresentationOptions`** + **`applicationShouldTerminate` Quit Interception** + **Truthful Status UI**, while guiding users who need OS-enforced lockdown to **Standard (non-admin) macOS account + System Settings > Screen Time**.
