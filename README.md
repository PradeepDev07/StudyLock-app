# StudyLock

**StudyLock** is a personal-use native macOS study lockdown application built with **Swift 6**, **SwiftUI**, **AppKit**, and **SwiftData**. It is designed specifically for **Apple Silicon Macs** (`macOS 15.0+`, `arm64`) and built in the cloud via **GitHub Actions** without requiring Xcode locally.

## Current Capabilities (Phase 5 — Accountability, Anti-Bypass, Integrity & Recovery)
- **Project & CI Foundation:** `XcodeGen` (`project.yml`) + GitHub Actions `macos-26` CI building, unit-testing, ad-hoc signing, and packaging `StudyLock-arm64.zip`.
- **Guardian Authorization & Recovery (`GuardianAuthorizationService`):** PBKDF2-HMAC-SHA256 (`310,000` iterations) password + 24-character `SecRandomCopyBytes` recovery key stored as salted verifiers in Legacy macOS Keychain, gating early cancellation, quit-during-lock, and mid-session restriction revocation.
- **Persistent Rate Limiting & Tamper-Evident Integrity:** HMAC-signed `AuthorizationRateLimiter` (immune to same-boot wall-clock changes), HMAC-SHA256 `SessionIntegrityService` across `active_session.json` v3 / `restriction_state.json` v2 / SwiftData, `.uncertain` restriction recovery state, and chained `SecurityAuditLog`.
- **Force-Quit Protection (`WatchdogService`):** Automatically installs and arms `~/Library/LaunchAgents/com.studylock.watchdog.plist` for every locked session (`PathState` `KeepAlive`, 15s throttle). Force Quit is a `SIGKILL` that no app can intercept, so launchd relaunches StudyLock and launch recovery restores the lock. The session-only plist is removed when the session ends unless you opt to keep it installed.
- **Study Environments, Controlled Browser & Restriction Engine:** Full environment CRUD, installed app catalog + `NSOpenPanel`, Punycode/DNS-boundary website matching, controlled `WKWebView` browser, unsandboxed `NSWorkspace` App Guard, and foreground `PresentationOptions`.
- **Session Execution & Recovery (`SessionEngine`):** Timestamp-accurate countdown (`Date`, `mach_continuous_time()`, `kern.bootuuid`), sleep/wake recalculation, crash/restart recovery, Dashboard metrics, and History.

## Current Limitations & Honest Boundaries
- **Scheduled Future Start Deferred:** Marked `Coming Later`; sessions start immediately.
- **Native macOS API Boundaries:** `FamilyControls` / `ManagedSettings` Screen Time app/web shielding is unavailable on native macOS desktop targets (iOS/iPadOS/Mac Catalyst only), and `NetworkExtension` (`NEFilterDataProvider`) requires Apple-approved System Extension entitlements unavailable to personal ad-hoc builds.
- **Admin User Limits:** Unsandboxed `NSWorkspace` App Guard is reactive (post-launch). Force-quit protection relaunches and re-locks the app, but an administrator can still `launchctl bootout` the agent, kill the watcher/app in an endless loop, or edit Keychain/Application Support files. See [MACOS_API_RESEARCH.md](Documentation/MACOS_API_RESEARCH.md), [PHASE_5_SECURITY_ARCHITECTURE.md](Documentation/PHASE_5_SECURITY_ARCHITECTURE.md), and [SECURITY_LIMITATIONS.md](Documentation/SECURITY_LIMITATIONS.md).
- **Manual Hardware Smoke Test Pending:** Live GUI, Legacy Keychain ACL prompts, `NSOpenPanel`, `launchctl` Watchdog relaunch, physical lid-close sleep/wake, and live external browser blocking require manual verification using [MANUAL_VERIFICATION_CHECKLIST.md](Documentation/MANUAL_VERIFICATION_CHECKLIST.md).

## Honest Scope & Documentation
- [PHASE_6_RELEASE_PLAN.md](Documentation/PHASE_6_RELEASE_PLAN.md) — Phase 6 release, signing, notarization, and versioning plan
- [RELEASE_PROCESS.md](Documentation/RELEASE_PROCESS.md) — Release workflow, optional GitHub secrets, and tagging guide
- [INSTALLATION.md](Documentation/INSTALLATION.md) — Download, SHA-256 verification, and Gatekeeper setup
- [UPGRADE_GUIDE.md](Documentation/UPGRADE_GUIDE.md) — Non-destructive upgrade and Keychain preservation guide
- [UNINSTALLATION.md](Documentation/UNINSTALLATION.md) — Safe LaunchAgent, binary, and optional data/Keychain cleanup
- [RELEASE_CHECKLIST.md](Documentation/RELEASE_CHECKLIST.md) — Pre-tag, CI, and post-release verification checklist
- [PHASE_5_IMPLEMENTATION_PLAN.md](Documentation/PHASE_5_IMPLEMENTATION_PLAN.md) — Phase 5 audit and implementation plan
- [PHASE_5_SECURITY_ARCHITECTURE.md](Documentation/PHASE_5_SECURITY_ARCHITECTURE.md) — Guardian, Keychain, rate limiter, integrity, audit, and watchdog design
- [SECURITY_LIMITATIONS.md](Documentation/SECURITY_LIMITATIONS.md) — Honest threat model, Keychain ACLs, and macOS administrator limits
- [MACOS_API_RESEARCH.md](Documentation/MACOS_API_RESEARCH.md) — Verified official Apple Developer documentation API & entitlement findings
- [TECHNICAL_FEASIBILITY.md](TECHNICAL_FEASIBILITY.md) — Hardware telemetry and platform feasibility summary
- [ROADMAP.md](ROADMAP.md) — Incremental build roadmap
- [BUILD_STATUS.md](BUILD_STATUS.md) — Latest build, unit test, and CI verification status
- [ARCHITECTURE.md](Documentation/ARCHITECTURE.md) — Module layout, state machines, and persistence design
- [SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md) — Supported enforcement boundaries and Standard vs. Admin user setup
- [MANUAL_VERIFICATION_CHECKLIST.md](Documentation/MANUAL_VERIFICATION_CHECKLIST.md) — Step-by-step macOS hardware checklist

## Development, Build & Testing Instructions

### Cloud CI (Automated on `push` / `pull_request` to `main` and `workflow_dispatch`)
1. Generates `StudyLock.xcodeproj` with `xcodegen generate`.
2. Runs `StudyLockTests` (`xcodebuild test -project StudyLock.xcodeproj -scheme StudyLock -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO`).
3. Builds the Release `arm64` `.app`, ad-hoc signs with `StudyLock/Resources/StudyLock.entitlements`, verifies with `codesign --verify --strict`, and uploads `StudyLock-arm64.zip` + `.sha256`.

### Local macOS Build & Test (on a Mac with Xcode & XcodeGen)
```bash
xcodegen generate
xcodebuild test -project StudyLock.xcodeproj -scheme StudyLock -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO
xcodebuild build -project StudyLock.xcodeproj -scheme StudyLock -configuration Release ARCHS=arm64 CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO
```

### Installing the CI Artifact on Apple Silicon Mac
1. Download `StudyLock-arm64.zip` from the latest GitHub Actions workflow artifact.
2. Unzip and move `StudyLock.app` into `/Applications` (avoids macOS App Translocation).
3. On first launch (ad-hoc signed personal build):
   - Open `StudyLock.app` once, dismiss the Gatekeeper notice, then go to **System Settings > Privacy & Security** and click **Open Anyway**, **or**
   - Run in Terminal:
     ```bash
     xattr -cr /Applications/StudyLock.app
     ```
