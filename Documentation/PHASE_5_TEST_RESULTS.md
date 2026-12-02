# StudyLock Phase 5 — Verification & CI Test Results

## 1. Verified GitHub Actions CI Run

| Field | Value |
|---|---|
| **Workflow** | `StudyLock macOS CI` (`.github/workflows/macos-ci.yml`) |
| **Run ID** | [`46678578236`](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46678578236) |
| **Job ID** | `142753252484` (`Build & Test (macOS arm64)`, duration `3m5s`) |
| **Commit** | `3747f81` (`3747f816f77c8ef2d406a9a9ad8834fea41d0233`) |
| **Runner OS** | macOS `26.7.2` (`25G332`), Image `macos-26-arm64` (`20261123.0526.1`) |
| **Toolchain** | `Xcode 26.6`, `Apple Swift version 6.3.3` (`swiftlang-6.3.3.1.3 clang-2100.1.1.101`), `XcodeGen 2.48.0`, SDK `MacOSX26.5.sdk` |
| **Compiler Warnings** | `0` Swift/Clang compiler warnings in Debug/Test and Release builds *(excluding Xcode boilerplate `appintentsmetadataprocessor` notice)* |
| **Test Outcome** | `** TEST SUCCEEDED **` — **77 / 77** tests passed, **0** failures, **0** skipped (`2.290s` test / `2.407s` total) |
| **Release Build** | `** BUILD SUCCEEDED **` (`arm64-apple-macos15.0`, Release) |
| **Code Signing** | `codesign --verify --strict --verbose=2` passed (`satisfies its Designated Requirement`) |
| **Packaged Artifact** | [`StudyLock-arm64.zip`](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46678578236/artifacts/15505056674) (`1,309,083` bytes, Artifact ID `15505056674`) |
| **Archive SHA-256** | `ee4aed64395bb07cc2acfdd9c7b5b55a47b0339de482ac02067e7bc11ffeb3dc` (`dist/StudyLock-arm64.zip`) |

---

## 2. Per-Suite Automated Test Breakdown

| Suite | Scope | Executed | Failures | Duration |
|---|---|---|---|---|
| `EnvironmentSnapshotTests` | Snapshot immutability & persistence | 2 | 0 | 0.075s |
| `GuardianAndRecoveryKeyTests` | PBKDF2-HMAC-SHA256, recovery key entropy, setup/verify/change/reset/removal, Keychain failure surfacing | 4 | 0 | 0.126s |
| `PersistenceAndDraftTests` | SwiftData models, validation, defaults | 8 | 0 | 0.061s |
| `RateLimiterAndAuditLogTests` | Progressive cooldowns, monotonic clock immunity, tamper fallback, HMAC-chained audit log & zero secret leakage | 2 | 0 | 0.032s |
| `RestrictionEngineAndSessionIntegrationTests` | Transactional activation/rollback, App Guard actions, revocation | 5 | 0 | 0.063s |
| `RestrictionStateMachineAndCapabilityTests` | Restriction transitions (including `.uncertain`) & macOS capabilities | 3 | 0 | 0.009s |
| `SessionClockTests` | Continuous-time tracking & drift/tamper detection | 9 | 0 | 0.229s |
| `SessionEngineLifecycleTests` | Start/complete/cancel/tick/quit lifecycle & audit wiring | 12 | 0 | 0.149s |
| `SessionIntegrityRecoveryAndWatchdogTests` | Signed snapshot/record tamper detection, uncertain recovery state, Watchdog install/arm/disarm/loop-breaker/uninstall | 3 | 0 | 0.088s |
| `SessionRecoveryAndDashboardTests` | Crash recovery, corrupted/missing files, dashboard metrics | 10 | 0 | 0.151s |
| `SessionStateMachineTests` | Core session state machine transitions & Guardian unlock guard | 10 | 0 | 0.016s |
| `StudyBrowserTests` | `WKWebView` controlled navigation & popup blocking | 2 | 0 | 0.897s |
| `StudyEnvironmentRepositoryTests` | Environment CRUD & real `/System/Applications` scanning | 4 | 0 | 0.423s |
| `WebsiteNormalizationAndMatcherTests` | Punycode/IDN, scheme/IP rejection, label-boundary matching | 3 | 0 | 0.005s |
| **Total (`StudyLockTests.xctest`)** | **Phases 1–5** | **77** | **0** | **2.407s** |

---

## 3. Scope Separation (Real APIs vs Test Doubles vs Manual Verification)

### Tested with Real macOS APIs in Automated CI
- Real `CommonCrypto` `CCKeyDerivationPBKDF` (`PBKDF2-HMAC-SHA256`, `SecRandomCopyBytes`, constant-time compare).
- Real `CryptoKit` `HMAC<SHA256>` manifest signing, rate-limit signing, and audit-log hash chaining.
- Real SwiftData `ModelContainer`, atomic JSON persistence (`active_session.json`, `restriction_state.json`, `rate_limit_state.json`, `security_audit.json`), and plist serialization.
- Real `WKWebView` navigation delegate, `/System/Applications` bundle inspection, and `NSWorkspace.runningApplications` inspection.

### Tested with Injected Test Doubles in Automated CI
- `InMemoryKeychainStore` (replacing live macOS Login Keychain interactive ACL prompts in headless CI) — real `LegacyMacOSKeychainStore` failure behavior is also invoked indirectly and verified for clean error handling (`-25308` under headless CI).
- `MockLaunchctlController` (verifying `bootstrap` / `bootout` arguments and plist content without mutating the CI runner's `~/Library/LaunchAgents`).
- `MockClockSource`, `MockWorkspaceController`, and mock restriction providers for deterministic timing, failure injection, and `.uncertain` state transitions.

### Requires Manual Verification on Target Mac (`MacBookAir10,1`, macOS 26.6.2)
- Live Legacy Keychain read/write and first-run ad-hoc ACL dialog behavior.
- Interactive Guardian setup, wrong-password cooldown UX across relaunch + clock change, recovery-key reset, and `Cmd+Q` blocking.
- Real `launchctl bootstrap` / `bootout` Watchdog plist registration, Login Items notification, and `kill -9` relaunch within `ThrottleInterval = 15s`.
- Complete procedures are documented in [MANUAL_VERIFICATION_CHECKLIST.md](MANUAL_VERIFICATION_CHECKLIST.md).
