# StudyLock

**StudyLock** is a personal-use native macOS study lockdown application built with **Swift 6**, **SwiftUI**, **AppKit**, and **SwiftData**. It is designed specifically for **Apple Silicon Macs** (`macOS 15.0+`, `arm64`) and built in the cloud via **GitHub Actions** without requiring Xcode locally.

## Current Capabilities (Phase 1 — Foundation)
- **Project & CI Foundation:** `XcodeGen` (`project.yml`) + GitHub Actions `macos-26` CI building, unit-testing, ad-hoc signing, and packaging `StudyLock-arm64.zip`.
- **Session State Machine:** Explicit `SessionStateMachine` governing `IDLE`, `CONFIGURING`, `STARTING`, `ACTIVE_LOCKED`, `GUARDIAN_AUTH`, `EXPIRED`, and `UNLOCKED` transitions.
- **Local Persistence:** SwiftData storage for `SessionPreset`, `StudySessionRecord`, and `AppPreferences` with 4 seeded presets (*Backend Development*, *DSA Practice*, *Exam Preparation*, *Deep Work*).
- **Phase 1 UI Shell:** Onboarding tour, Dashboard with preset shortcuts and real SwiftData metrics/history queries, Session Setup (name, optional goal, duration presets/custom validation, scheduled start toggle, strictness profile, allowed apps/websites, and live configuration summary), Presets management (duplicate/load/delete custom presets), History shell, Settings, and a Phase 3 Restricted Browser preview.

## Current Limitations (Planned in Phases 2–7)
- **No Active Session Execution Yet (Phase 2):** Clicking `Start Session (Enables in Phase 2)` displays a Phase 2 readiness notice; live countdown timers, timestamp/sleep recovery (`SessionClockMonitor`), and crash recovery snapshots (`ActiveLockSnapshotStore`) are not yet implemented.
- **No Built-in Restricted Browser Yet (Phase 3):** The Restricted Browser tab is currently an informational placeholder.
- **No Guardian Auth or App Guard Yet (Phases 4–5):** Password/Recovery Key exit authorization and unsandboxed `NSWorkspace` app blocking / kiosk presentation are not yet active.
- **macOS Hardware Smoke Test:** Phase 1 builds and unit tests are verified on GitHub Actions `macos-26`; interactive GUI launch on a physical MacBook Air M1 (`macOS 26.6.2`) has not yet been manually run from this workspace.

## Honest Scope & Documentation
- [TECHNICAL_FEASIBILITY.md](TECHNICAL_FEASIBILITY.md) — Verified macOS API capabilities, entitlement limits, and hardware alignment
- [ROADMAP.md](ROADMAP.md) — Phase 0–7 incremental build plan
- [BUILD_STATUS.md](BUILD_STATUS.md) — Latest build, unit test, and CI verification status
- [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) — Module layout, state machine, and persistence design
- [Documentation/SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md) — 4-layer enforcement boundaries and Standard vs. Admin user setup

## Development, Build & Testing Instructions

### Cloud CI (Automated on `push` / `pull_request` to `main`)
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
