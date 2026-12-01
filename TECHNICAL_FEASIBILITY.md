# StudyLock — Technical Feasibility Report

**Target Machine Profile (Verified Telemetry):**
- **Hardware:** MacBook Air M1 (`MacBookAir10,1`), Apple M1 (8 cores), 8 GB RAM, APFS storage (~17.5 GB free)
- **Operating System:** macOS 26.6.2 (`Build 25G83`, Darwin `25.6.0`, `arm64`)
- **Tooling:** No local Xcode IDE; Command Line Tools installed (`Swift 6.2.1`, `SDK 26.1`); authoring in GitHub Codespaces, building/testing on GitHub Actions (`macos-26`, `arm64`)
- **Security Posture:** SIP enabled, Gatekeeper enabled, FileVault on, Firewall on, no MDM/configuration profiles
- **Account & Power Context:** Primary user `macki` (`uid=501`) holds `admin` privileges (`80(admin)`); 1-minute system sleep timer; 5:00 AM daily scheduled shutdown (`com.shutdown.daily.plist`); existing login items include `Jomo`, `Comet`, `ProtonVPN`, `Shottr`

---

## 1. Feasibility Summary

| Capability | Status | Implementation Mechanism | Honest Limitation |
|---|---|---|---|
| Native SwiftUI `.app` built without local Xcode | **Feasible** | `XcodeGen` (`project.yml`) + `xcodebuild` on GitHub Actions `macos-26` (`arm64`) | Ad-hoc signed artifacts trigger macOS Gatekeeper once per build (`Open Anyway` or `xattr -cr`) |
| Built-in Restricted Browser (`WKWebView`) | **Feasible** | `WKNavigationDelegate` + `WKUIDelegate` + `WKContentRuleListStore` | Applies **only inside StudyLock's built-in browser**; does not restrict Safari, Chrome, Comet, etc. |
| App Quit Interception (`Cmd+Q` / Dock Quit) | **Feasible** | `NSApplicationDelegate.applicationShouldTerminate` + `NSSupportsSuddenTermination = NO` | Does not stop `kill -9` or Activity Monitor Force Quit by an Admin user |
| App Monitoring & Blocking | **Feasible (Reactive)** | **Unsandboxed** `NSWorkspace` notifications + `NSRunningApplication.terminate()` / `forceTerminate()` | Acts post-launch (brief flash possible before termination); requires non-sandboxed build |
| Kiosk Focus (`Cmd+Tab` / Force Quit GUI Block) | **Partial (Foreground Only)** | `NSApplication.PresentationOptions` (`.hideDock`, `.disableProcessSwitching`, `.disableForceQuit`) | Active **only while StudyLock is foreground**; disabled automatically when user works in an allowed app like VS Code |
| System-Wide Screen Time / App Shielding (`FamilyControls` / `ManagedSettings`) | **Not Feasible** | N/A | Requires paid Apple Developer Program ($99/yr) + Apple approval, AND `ApplicationToken` shielding is **iOS/iPadOS/visionOS-only** (not supported on macOS desktop) |
| System-Wide Network / Exec Blocking (`NEFilterDataProvider` / `EndpointSecurity`) | **Not Feasible** | N/A | Require System Extensions, paid Apple Developer account ($99/yr), provisioning profiles, and explicit Apple backend approval; rejected by `amfid`/`sysextd` when ad-hoc signed |
| Crash / Shutdown / Sleep Recovery | **Feasible** | Timestamp + `CLOCK_CONTINUOUS_RAW` tracking + atomic HMAC-SHA256 lock snapshot + `LaunchAgent` `PathState` watchdog | User holding `admin` privileges can unload LaunchAgents (`launchctl bootout`) |
| Guardian Password & Rate Limiting | **Feasible** | `CommonCrypto` PBKDF2-HMAC-SHA256 + Legacy macOS Keychain + persisted backoff counter | `kSecUseDataProtectionKeychain` fails (`-34018`) under ad-hoc signing; legacy Keychain ACLs prompt across ad-hoc binary rebuilds unless using a persistent self-signed `.p12` |

---

## 2. Critical API & Entitlement Findings

### 2.1 `FamilyControls`, `ManagedSettings`, `DeviceActivity`
- `com.apple.developer.family-controls` requires a paid Apple Developer membership and explicit Apple distribution approval.
- Even with an account, `FamilyActivityPicker` and `ManagedSettingsStore.shield.applications` (`ApplicationToken`) do **not** shield native macOS desktop applications. StudyLock therefore does **not** link `FamilyControls` or claim Screen Time API enforcement.

### 2.2 `ScreenTime` Framework (`STWebpageController`, `STScreenTimeConfigurationObserver`)
- `STScreenTimeConfigurationObserver` is strictly read-only (`enforcesChildRestrictions`), tied to Apple Family Sharing. System Screen Time remains a complementary OS control configured manually in **System Settings > Screen Time**.

### 2.3 `NetworkExtension` (`NEFilterDataProvider`) & `EndpointSecurity` (`es_new_client`)
- Both require System Extensions (`com.apple.developer.system-extension.install`), paid Apple Developer enrollment, provisioning profiles, and explicit Apple entitlement approval. Ad-hoc and self-signed binaries fail `amfid` / `sysextd` validation.

### 2.4 AppKit `NSWorkspace` & `NSApplication.PresentationOptions`
- Sandboxed apps always receive `false` from `NSRunningApplication.terminate()` / `forceTerminate()` when targeting other apps. StudyLock **must** disable App Sandbox (`com.apple.security.app-sandbox = false`).
- `.disableProcessSwitching`, `.disableForceQuit`, and `.disableSessionTermination` throw `NSInvalidArgumentException` unless paired with `.hideDock` or `.autoHideDock`, and take effect only while StudyLock is the active foreground application.

### 2.5 Keychain & TCC Signing Behavior on Apple Silicon
- On Apple Silicon, unsigned binaries are killed immediately by the kernel; ad-hoc signing (`codesign --sign -`) satisfies kernel execution.
- Because `kSecUseDataProtectionKeychain` requires a Team ID and provisioned `keychain-access-groups` (returning `-34018` on ad-hoc builds), StudyLock uses the **Legacy macOS Keychain** API (`SecItemAdd` / `SecItemCopyMatching` without `kSecUseDataProtectionKeychain`).
- Rebuilding with pure ad-hoc signatures changes the binary CDHash, resetting TCC grants (`Accessibility`) and prompting legacy Keychain ACLs once per build. Phase 7 supports an optional persistent self-signed `.p12` certificate in GitHub Secrets to keep identity stable without a paid Developer account.

---

## 3. Four-Layer Security Model

1. **Layer 1 — App-Level Enforcement (Implemented in StudyLock):** Explicit FSM, continuous-time tamper checking, HMAC-signed lock snapshot, read-only locked UI, `applicationShouldTerminate` interception, `WKWebView` allow-list browser, unsandboxed `NSWorkspace` App Guard (blocking unapproved apps and external browsers including Safari, Chrome, Firefox, Arc, Brave, Edge, and `Comet`), Strict Focus `PresentationOptions`, PBKDF2 + rate-limited Guardian Auth.
2. **Layer 2 — OS-Level Mechanisms:** Dormant-until-locked `LaunchAgent` (`PathState` `KeepAlive`) for automatic crash/kill recovery; optional manual **System Settings > Screen Time** passcode held by the Guardian.
3. **Layer 3 — Account-Level Separation (Strongest Practical Protection):** Creating a **Standard (Non-Admin) macOS user account** for study sessions while keeping `macki` (Admin) reserved for Guardian management prevents `sudo`, `kill -9` on root services, `/Applications` tampering, clock tampering, and Screen Time changes.
4. **Layer 4 — Impossible Guarantees on a Single Admin Account:** While logged into an `admin` account (`macki`), no software-only user-space app can block `sudo`, `kill -9`, `launchctl bootout`, deleting user support files, or rebooting to Recovery Mode.
