# StudyLock

**StudyLock** is a personal-use native macOS study lockdown application built with **Swift 6**, **SwiftUI**, **AppKit**, and **SwiftData**. It is designed specifically for **Apple Silicon Macs** (`macOS 15.0+`, `arm64`) and built in the cloud via **GitHub Actions** without requiring Xcode locally.

## Current Capabilities (Phase 3 & 4 — Study Environment, Controlled Browser & Restriction Engine)
- **Project & CI Foundation:** `XcodeGen` (`project.yml`) + GitHub Actions `macos-26` CI building, unit-testing, ad-hoc signing, and packaging `StudyLock-arm64.zip`.
- **Study Environments (`StudyEnvironmentRepository`):** Full CRUD, default environment management, native `NSOpenPanel` + installed macOS app discovery/relocation validation, strict Punycode/DNS-boundary website allowlists, and immutable start-time `EnvironmentSnapshot`s.
- **Controlled Study Browser (`WKWebView`):** Native browser enforcing HTTP/HTTPS-only navigation, server redirects, subframes, `target="_blank"` popups, and blocked navigation pages strictly within StudyLock.
- **Restriction Capability & Enforcement (`RestrictionEngine`):** Truthful macOS capability inspection (`WKWebView`, unsandboxed `NSWorkspace` App Guard, foreground `PresentationOptions`), explicit App Guard authorization flow, configurable policies (`Strict Study`, `Balanced Study`, `Browser-Focused Study`, `Custom`), transactional session integration, idempotent cleanup, and crash recovery.
- **Session Execution & Recovery (`SessionEngine`):** Timestamp-accurate countdown (`Date`, `mach_continuous_time()`, `kern.bootuuid`), sleep/wake recalculation, crash/restart recovery (`active_session.json` v2 + `restriction_state.json`), Dashboard metrics, and History.

## Current Limitations & Honest Boundaries
- **Scheduled Future Start Deferred:** Marked `Coming Later`; sessions start immediately.
- **Native macOS API Boundaries:** `FamilyControls` / `ManagedSettings` Screen Time app/web shielding is unavailable on native macOS desktop targets (iOS/iPadOS/Mac Catalyst only), and `NetworkExtension` (`NEFilterDataProvider`) requires Apple-approved System Extension entitlements unavailable to personal ad-hoc builds.
- **Admin User Limits:** Unsandboxed `NSWorkspace` App Guard is reactive (post-launch) and cannot prevent `kill -9`, Activity Monitor Force Quit, or Terminal commands on an administrator account. See [MACOS_API_RESEARCH.md](Documentation/MACOS_API_RESEARCH.md) and [SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md).
- **Manual Hardware Smoke Test Pending:** Live GUI, `NSOpenPanel`, physical lid-close sleep/wake, and live external browser blocking require manual verification using [MANUAL_VERIFICATION_CHECKLIST.md](Documentation/MANUAL_VERIFICATION_CHECKLIST.md).

## Honest Scope & Documentation
- [MACOS_API_RESEARCH.md](Documentation/MACOS_API_RESEARCH.md) — Verified official Apple Developer documentation API & entitlement findings
- [TECHNICAL_FEASIBILITY.md](TECHNICAL_FEASIBILITY.md) — Hardware telemetry and platform feasibility summary
- [ROADMAP.md](ROADMAP.md) — Incremental build roadmap
- [BUILD_STATUS.md](BUILD_STATUS.md) — Latest build, unit test, and CI verification status
- [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) — Module layout, state machines, and persistence design
- [Documentation/SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md) — Supported enforcement boundaries and Standard vs. Admin user setup
- [Documentation/MANUAL_VERIFICATION_CHECKLIST.md](Documentation/MANUAL_VERIFICATION_CHECKLIST.md) — Step-by-step macOS hardware checklist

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
