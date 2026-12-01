# StudyLock Security & Restriction Model

StudyLock enforces a **truthful, user-space native macOS security model** built strictly on verified, officially supported macOS APIs. See [MACOS_API_RESEARCH.md](MACOS_API_RESEARCH.md) for primary Apple documentation evidence.

## 1. Supported Enforcement Layers
1. **Controlled In-App Browser (`WebKit` `WKWebView`):**
   - Evaluates main-frame navigations, server redirects (`navigationResponse`), `target="_blank"` popups (`createWebViewWith`), and subframes against `EnvironmentSnapshot.allowedWebsites`.
   - Permits `http` and `https` only; rejects `javascript:`, `file:`, `data:`, `about:`, custom app schemes, raw IPv4/IPv6 navigation, and lookalike/substring domains.
   - **Boundary:** Controls navigation solely inside StudyLock's built-in browser window.
2. **Unsandboxed App Guard (`AppKit` `NSWorkspace` + `NSRunningApplication`):**
   - Requires explicit user authorization via `RestrictionAuthorizationManager` and `com.apple.security.app-sandbox = false`.
   - Monitors `didLaunchApplicationNotification`, `didActivateApplicationNotification`, and currently running `.regular` GUI applications, terminating/hiding unapproved apps and external browsers (`Safari`, `Chrome`, `Firefox`, `Arc`, `Brave`, `Edge`, `Opera`, `Vivaldi`, `DuckDuckGo`, `Comet`, etc.) while strictly protecting critical macOS system processes (`Finder`, `Dock`, `loginwindow`, `SystemUIServer`, `ControlCenter`, `NotificationCenter`, `SecurityAgent`, `WindowManager`, `Spotlight`, etc.) and StudyLock itself.
   - **Boundary:** Reactive post-launch enforcement; a brief window flash can occur and CLI utilities inside an allowed Terminal are not blocked.
3. **Foreground Kiosk Presentation (`NSApplication.PresentationOptions`):**
   - When enabled by policy (`Strict Study` / `Custom`) and StudyLock is foregrounded, sets `.hideDock`, `.disableProcessSwitching`, and `.disableForceQuit`. Automatically cleared when resigning active or ending the session.
4. **Accidental Quit Interception (`NSApplicationDelegate.applicationShouldTerminate`):**
   - Intercepts `Cmd+Q` and Dock Quit during active sessions, prompting the user to keep studying or explicitly cancel and restore the environment.
5. **Immutable Session Snapshots & Crash Reconciliation:**
   - Captures `EnvironmentSnapshot` at session start (`active_session.json` + SwiftData) and persists `restriction_state.json`. On launch after a crash or force-quit, reconciles session and restriction state and cleans up stale restrictions if expired.

## 2. Unsupported / Unavailable OS-Level Capabilities (Truthfully Reported)
- **`FamilyControls` / `ManagedSettings` / `DeviceActivity`:** Unavailable on native macOS desktop targets (iOS/iPadOS/Mac Catalyst only per Apple documentation) and gated behind Apple's `com.apple.developer.family-controls` entitlement.
- **System-Wide Network Filtering (`NEFilterDataProvider` / `EndpointSecurity`):** Requires System Extension entitlements, paid Apple Developer Program enrollment, provisioning profiles, and Apple approval.
- **Administrator Account Limits:** On an `admin` account, no user-space app can prevent `kill -9`, Activity Monitor Force Quit, `sudo`, Fast User Switching, or manual file deletion. For stronger OS-level restrictions, study from a **Standard (non-admin)** macOS account alongside admin-managed **System Settings > Screen Time**.

## 3. Privacy Guarantees
- No telemetry, analytics, cloud sync, browsing-history collection, or administrator credential storage.
- All environments, snapshots, and session records remain local under `~/Library/Application Support/StudyLock/`.
