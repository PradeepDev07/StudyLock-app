# StudyLock Build Status

| Field | Value |
|---|---|
| **Current Phase** | Phase 3 & 4 — Study Environment, Controlled Browser & Restriction Engine (CI Build & Unit Tests Verified; Live macOS GUI & Hardware Verification Pending) |
| **Target Platform** | macOS 15.0+ (`arm64` Apple Silicon; target user OS: macOS 26.6.2) |
| **CI Runner** | GitHub Actions `macos-26` (`macos-26-arm64`, OS `26.7.2` Build `25G332`) |
| **Toolchain Verified** | `Xcode 26.6` (`17F113`), `Apple Swift 6.3.3` (`Swift 6.0` mode), `XcodeGen 2.48.0`, SDK `macosx26.5` |
| **Verified Code & Test CI Run** | [#46666076670](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46666076670) — **Success** (commit `d54c318`) |
| **Build Result** | `xcodegen generate` succeeded; Debug test build & Release `arm64` build succeeded with 0 Swift compiler warnings; `codesign --verify --strict` passed |
| **Test Result** | `68 / 68` tests passed (`2` in `EnvironmentSnapshotTests`, `8` in `PersistenceAndDraftTests`, `5` in `RestrictionEngineAndSessionIntegrationTests`, `3` in `RestrictionStateMachineAndCapabilityTests`, `9` in `SessionClockTests`, `12` in `SessionEngineLifecycleTests`, `10` in `SessionRecoveryAndDashboardTests`, `10` in `SessionStateMachineTests`, `2` in `StudyBrowserTests`, `4` in `StudyEnvironmentRepositoryTests`, `3` in `WebsiteNormalizationAndMatcherTests`), `0` failures, `0` skipped |
| **Latest Verified Artifact** | [`StudyLock-arm64.zip`](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46666076670/artifacts/15498335185) (`1,015,425` bytes; SHA-256 `b66b18cf19c449071ef3104cca4970be6cfd583a12d9d8475a6e213757eec283`) |

## Features Verified (Phase 1 + Phase 2 + Phase 3 + Phase 4 Scope)
- **Project Scaffolding & CI:** `XcodeGen` (`project.yml`) generates `StudyLock` and `StudyLockTests`; GitHub Actions `macos-26` builds, unit-tests, ad-hoc signs (`codesign --verify --strict`), and packages `StudyLock-arm64.zip` + `.sha256`.
- **Study Environments (`StudyEnvironmentRepository` / `ApplicationCatalogService`):** SwiftData-backed environment CRUD, rename, duplicate, delete with last-environment protection, default environment tracking, installed macOS app discovery (`/System/Applications` verified on CI), `NSOpenPanel` picker, LaunchServices relocation/missing bundle validation, and duplicate/self guards.
- **Website Normalization & Matching (`WebsiteNormalization` / `WebsiteAllowlistMatcher`):** IDN/Punycode normalization, IPv4/IPv6 rejection, scheme/userinfo checks, and strict DNS label-boundary matching (`.exactOnly`, `.exactAndWWW`, `.includeSubdomains`).
- **Controlled Study Browser (`StudyBrowserViewModel` / `StudyBrowserNavigationPolicy`):** `WKWebView` with `WKNavigationDelegate` + `WKUIDelegate` enforcing HTTP/HTTPS-only navigation, redirects, subframes, popups, blocked screen, and error handling.
- **Environment Snapshots (`EnvironmentSnapshot` / `ActiveSessionSnapshotStore` v2):** Immutable start-time snapshots with SwiftData + JSON persistence, v1 migration, and corruption handling.
- **Restriction Capability, Authorization & Engine (`RestrictionEngine`):** Official-API-verified capability inspection, explicit App Guard authorization flow, configurable policies (`Strict Study`, `Balanced Study`, `Browser-Focused Study`, `Custom`), `RestrictionStateMachine`, `BrowserRestrictionProvider`, `MacOSAppRestrictionProvider` (unsandboxed `NSWorkspace` App Guard + protected OS safe-list + foreground `PresentationOptions`), transactional activation/rollback, idempotent deactivation, and `restriction_state.json` crash recovery.
- **Session Lifecycle (`SessionEngine` / `SystemLifecycleMonitor`):** Start/completion/cancellation/expiration/sleep/wake/restart recovery integrated with `RestrictionEngine`.

## Known Limitations & Unverified Items
- **Unavailable OS-Level Screen Time / Filtering APIs:** `FamilyControls` and `ManagedSettings` are not available on native macOS desktop targets (iOS/iPadOS/Mac Catalyst only), and `NetworkExtension` (`NEFilterDataProvider`) requires Apple-approved System Extension entitlements unavailable to personal ad-hoc builds.
- **Interactive macOS GUI & Hardware Verification:** Developing in Linux Codespaces without a live macOS desktop means SwiftUI rendering, `NSOpenPanel`, live external browser/app termination, `PresentationOptions` foreground focus, and physical MacBook Air M1 (`macOS 26.6.2`) lid-close sleep/wake cycles are **NOT VERIFIED** by CI and require manual verification using [MANUAL_VERIFICATION_CHECKLIST.md](Documentation/MANUAL_VERIFICATION_CHECKLIST.md).
- **Xcode Build Log Notice:** `appintentsmetadataprocessor` logs `Metadata extraction skipped. No AppIntents.framework dependency found.` during Release/Debug builds (benign Xcode 26 tool message; no App Intents are used).
