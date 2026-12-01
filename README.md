# StudyLock

**StudyLock** is a personal-use native macOS study lockdown application built with **Swift 6**, **SwiftUI**, **AppKit**, and **SwiftData**. It is designed specifically for **Apple Silicon Macs** (`macOS 15.0+`, `arm64`) and built in the cloud via **GitHub Actions** without requiring Xcode locally.

## Current Capabilities (Phase 2 — Session Functionality & Recovery)
- **Project & CI Foundation:** `XcodeGen` (`project.yml`) + GitHub Actions `macos-26` CI building, unit-testing (`49/49` passing), ad-hoc signing, and packaging `StudyLock-arm64.zip`.
- **Session Execution (`SessionEngine`):** Full session start/completion lifecycle with validation, duplicate active session prevention, transactional SwiftData + snapshot rollback, throttled auto-completion error recovery, and `ActiveSessionView` / cross-tab `SessionCompletionView`.
- **Timestamp & Sleep/Wake Clock (`ClockSource` / `SessionClockMonitor`):** Timestamp-based remaining time and progress backed by `Date`, `mach_continuous_time()`, and `kern.bootuuid`, paired with `SystemLifecycleMonitor` (`NSWorkspace` sleep/wake + `NSApplication` lifecycle notifications).
- **Crash & Restart Recovery (`ActiveSessionSnapshotStore`):** Versioned atomic `active_session.json` snapshot store + SwiftData reconciliation for app restarts, crashes, expired-while-closed completion, corrupted/unsupported snapshots, and duplicate active record cleanup.
- **Dashboard, History, Presets & Dev Mode:** Live `DashboardMetrics` (no mock stats), deduplicated `HistoryView`, custom `SessionPreset` CRUD, and `DEV / TESTING ONLY` 10s/30s/60s test sessions.

## Current Limitations (Planned in Phases 3–7 & Manual Verification)
- **Scheduled Future Start Deferred:** Scheduled future start execution is marked `Coming Later` in `SessionSetupView`; sessions begin immediately when started.
- **No Built-in Restricted Browser Yet (Phase 3):** The Restricted Browser tab is currently an informational placeholder.
- **No Guardian Auth or App Guard Yet (Phases 4–5):** Password/Recovery Key exit authorization and unsandboxed `NSWorkspace` app blocking / kiosk presentation are not yet active.
- **macOS Hardware Smoke Test Pending:** Phase 2 builds and 49 unit tests are verified on GitHub Actions `macos-26`; interactive GUI rendering, force-quit recovery, and physical lid-close sleep/wake cycles on MacBook Air M1 (`macOS 26.6.2`) still require manual verification using `StudyLock-arm64.zip`.

## Honest Scope & Documentation
- [TECHNICAL_FEASIBILITY.md](TECHNICAL_FEASIBILITY.md) — Verified macOS API capabilities, entitlement limits, and hardware alignment
- [ROADMAP.md](ROADMAP.md) — Phase 0–7 incremental build plan
- [BUILD_STATUS.md](BUILD_STATUS.md) — Latest build, unit test, and CI verification status
- [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) — Module layout, state machine, and persistence design
- [Documentation/SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md) — 4-layer enforcement boundaries and Standard vs. Admin user setup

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
