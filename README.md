# StudyLock

**StudyLock** is a personal-use native macOS study lockdown application built with **Swift 6**, **SwiftUI**, **AppKit**, **SwiftData**, and **WebKit** (`WKWebView`). It is designed specifically for **Apple Silicon Macs** and built in the cloud via **GitHub Actions** without requiring Xcode locally.

## Key Features (Planned Across Phases 1–7)
- **Session Engine & Explicit State Machine:** Reliable timestamp + continuous-time countdown, sleep/shutdown recovery, and tamper-evident lock state.
- **Presets & Session Configuration:** Customizable presets (*Backend Development*, *DSA Practice*, *Exam Preparation*, *Deep Work*, *Custom*), allowed apps, allowed websites, strictness profiles, and scheduled start.
- **Built-in Restricted Browser (`WKWebView`):** Strict domain/subdomain allow-listing with redirect, popup, and external URL-scheme blocking inside StudyLock.
- **Unsandboxed App Guard (`NSWorkspace`):** Monitors and blocks unapproved apps (including external browsers such as Safari, Chrome, Firefox, Arc, Brave, Edge, and Comet unless explicitly allowed) during active sessions, plus optional Strict Single-App Focus (`PresentationOptions`).
- **Guardian Exit Authorization:** PBKDF2-HMAC-SHA256 password hashing, macOS Keychain secret storage, progressive lockout rate limiting, and one-time 24-character Guardian Recovery Key.

## Honest Scope & Documentation
- [TECHNICAL_FEASIBILITY.md](TECHNICAL_FEASIBILITY.md) — Verified macOS API capabilities, entitlement limits, and hardware alignment
- [ROADMAP.md](ROADMAP.md) — Phase 0–7 incremental build plan
- [BUILD_STATUS.md](BUILD_STATUS.md) — Current build & CI verification status
- [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) — Module layout, state machine, persistence, and clock design
- [Documentation/SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md) — 4-layer enforcement boundaries and Standard vs. Admin user setup

## Cloud Build & Installing on Your Apple Silicon Mac
All builds compile natively on GitHub Actions (`macos-26` `arm64` runner) via `XcodeGen` + `xcodebuild`.

1. Download `StudyLock-arm64.zip` from the GitHub Actions workflow artifact (or Releases).
2. Unzip and drag `StudyLock.app` into `/Applications` (avoids macOS App Translocation).
3. On first launch (because personal CI builds are ad-hoc signed without a paid Apple Developer ID):
   - Open `StudyLock.app` once, dismiss the Gatekeeper notice, then go to **System Settings > Privacy & Security** and click **Open Anyway**; **or**
   - Run in Terminal:
     ```bash
     xattr -cr /Applications/StudyLock.app
     ```
