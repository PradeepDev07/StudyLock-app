# StudyLock — Security Limitations & Honest Threat Model

StudyLock Phase 5 significantly raises intentional friction, accountability, and crash/tamper detection for self-directed study sessions. However, StudyLock is a user-space macOS application—it is **not** an unbypassable kiosk or MDM lockdown.

## 1. macOS Administrator Account Bypasses
While logged into an administrator account (`80(admin)`), no user-space application can prevent:
- Terminating StudyLock with `kill -9 <pid>` or Activity Monitor **Force Quit**. macOS delivers these as `SIGKILL`, which bypasses `applicationShouldTerminate` entirely. StudyLock mitigates the gap by auto-arming a LaunchAgent during every locked session, so launchd relaunches the app and launch recovery restores the lock. An administrator can still repeatedly kill it or unload the agent.
- Unloading or deleting the force-quit protection LaunchAgent (`launchctl bootout gui/$UID/com.studylock.watchdog` or removing `~/Library/LaunchAgents/com.studylock.watchdog.plist`).
- Deleting or replacing files under `~/Library/Application Support/StudyLock/`.
- Deleting Keychain items manually in **Keychain Access.app** or via `security delete-generic-password`.
- Rebooting into macOS Recovery Mode or using Fast User Switching.

**Strongest Practical Mitigation:** Run daily study sessions inside a **Standard (non-admin) macOS user account** while keeping the administrator password and **System Settings > Screen Time** passcode held by an accountability partner / Guardian.

## 2. Legacy Keychain & Ad-Hoc Signing Behavior
- Because StudyLock is built and ad-hoc signed in CI (`CODE_SIGN_IDENTITY = "-"`), `kSecUseDataProtectionKeychain` is unavailable (`-34018`).
- Each ad-hoc rebuild changes the binary's CDHash, which may trigger a one-time macOS Keychain ACL confirmation dialog ("StudyLock wants to access key ... in your keychain") after updating `StudyLock.app`. Using a persistent self-signed `.p12` or Apple Developer certificate eliminates per-build ACL prompts.

## 3. Audit Log & Integrity Boundaries
- HMAC-SHA256 chaining in `security_audit.json`, `active_session.json`, `restriction_state.json`, and `rate_limit_state.json` detects file editing, truncation, and hand-crafted JSON mismatches by processes without the Keychain key.
- It is **tamper-evident, not tamper-proof** against a user who holds the macOS login Keychain password and intentionally deletes or extracts Keychain items.

## 4. Force-Quit Protection (LaunchAgent) Limitations
- The LaunchAgent is installed and armed automatically for every **locked session**, even when the "keep installed between sessions" preference is off. The session-only plist is removed when the session ends.
- Installing the plist writes a standard `~/Library/LaunchAgents/` background item, which can trigger macOS's transparent "Background Items Added" notification.
- Any quit that macOS actually allows reaches `applicationWillTerminate`, which intentionally disarms the agent before exit. While a session is locked, an ordinary `Cmd+Q` (and macOS logout/shutdown requests) is first evaluated by `applicationShouldTerminate` and can be cancelled until the session ends or the Guardian authorizes a controlled quit.
- Only unexpected termination (`kill -9`, Activity Monitor Force Quit, crash) skips `applicationWillTerminate`; while armed, a long-lived watcher relaunches StudyLock normally within a few seconds. The watcher only calls `open` when the StudyLock process is actually gone, so it never opens duplicate instances or repeatedly steals focus. After a relaunch the watcher exits once and launchd restarts it after `ThrottleInterval = 15s`, which bounds a crash loop.
- The loop breaker never disarms a persisted lock. After 8 launches inside 180 seconds it records the loop but leaves the session protected, so repeated force quits cannot disable the lock. An administrator can still unload the LaunchAgent or kill the app in an endless loop.

## 5. System-Wide OS Enforcement Limits
- `FamilyControls` / `ManagedSettings` Screen Time shielding is unavailable on native macOS desktop targets (iOS/iPadOS/Mac Catalyst only).
- `NetworkExtension` (`NEFilterDataProvider`) requires paid Apple Developer Program enrollment and Apple System Extension approval.
- StudyLock's `WKWebView` allowlist applies only inside StudyLock; external browsers are managed reactively via unsandboxed `NSWorkspace` App Guard when enabled and authorized.
