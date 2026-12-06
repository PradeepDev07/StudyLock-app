# StudyLock — Phase 6 Release & Signing Plan

## 1. Rule 0 Repository Audit Findings

- **Target Platform & Toolchain (`project.yml`):** `macOS 15.0+` (`arm64` Apple Silicon), `SWIFT_VERSION: "6.0"`, `SWIFT_STRICT_CONCURRENCY: complete`, bundle ID `com.studylock.app`, target user hardware `MacBookAir10,1` (`macOS 26.6.2`).
- **Pre-Phase 6 Signing Configuration:** `CODE_SIGN_IDENTITY: "-"`, `CODE_SIGNING_REQUIRED: NO`, `CODE_SIGN_STYLE: Manual`, `ENABLE_HARDENED_RUNTIME: NO`. CI ran `codesign --force --deep --sign - --entitlements StudyLock/Resources/StudyLock.entitlements "$APP_PATH"` and verified with `codesign --verify --strict --verbose=2`.
- **Entitlements (`StudyLock/Resources/StudyLock.entitlements`):** Contains `com.apple.security.app-sandbox = false` (required so unsandboxed `NSWorkspace` App Guard can inspect and terminate distraction apps). `WKWebView` runs JIT inside system `com.apple.WebKit.WebContent` XPC processes, so StudyLock does not request `allow-jit`, `allow-unsigned-executable-memory`, or `disable-library-validation`.
- **Pre-Phase 6 Versioning:** `project.yml` previously hardcoded `CFBundleShortVersionString: "0.1.0"` and `CFBundleVersion: "1"`. No Git tags existed (`git tag -l` empty), no `scripts/` directory existed, and `SettingsView` did not display the installed app version/build.
- **Persistent User Storage Locations (Preserved Across Upgrades):**
  - Application bundle: `/Applications/StudyLock.app`
  - Application Support (`~/Library/Application Support/StudyLock/`): `StudyLock.store` (+ `-wal`/`-shm`), `active_session.json`, `restriction_state.json`, `restriction_authorization.json`, `rate_limit_state.json`, `security_audit.json`, optional `watchdog_armed.flag` & `watchdog_relaunch_history.json`
  - Legacy macOS Keychain (`service = com.studylock.app.security`): `guardian.password.v1`, `guardian.recovery.v1`, `integrity.hmac_key.v1`
  - Force-Quit Protection LaunchAgent: `~/Library/LaunchAgents/com.studylock.watchdog.plist` (`com.studylock.watchdog`), auto-installed for locked sessions
- **Verified Baseline CI:** Run `#46678578236` (`Job 142753252484`, commit `3747f81`; docs finalized at `65ef79e`) passed `77/77` automated tests with `0` Swift compiler warnings, Release `arm64` build, strict ad-hoc signature verification, and `StudyLock-arm64.zip` (`1,309,083` bytes).

---

## 2. Signing Architecture (Clean 3-Mode Separation)

| Mode | Identity & Flags | Hardened Runtime | Keychain & ACL Behavior | Gatekeeper & Notarization |
|---|---|---|---|---|
| **Ad-hoc Testing Mode** *(Default when CI secrets absent)* | `CODE_SIGN_IDENTITY="-"`, `CODE_SIGNING_REQUIRED=NO`, `StudyLock/Resources/StudyLock.entitlements` | Off (`ENABLE_HARDENED_RUNTIME=NO`) | Legacy macOS Keychain (`com.studylock.app.security`); CDHash changes each rebuild, which can trigger a single macOS Keychain ACL prompt per app update | Non-notarized; requires Finder **Open Anyway** or `xattr -cr /Applications/StudyLock.app` |
| **Locally Signed Testing Mode** | Local self-signed or Apple Development certificate (`--sign "<Identity>"`, optional `--timestamp=none`) | Optional (`--options runtime` testable locally) | Legacy macOS Keychain with **stable** Designated Requirement tied to local certificate — prevents repeated Keychain ACL prompts across rebuilds on that Mac | Local machine trust only (must trust local certificate) |
| **Developer ID Distribution Mode** *(Automatic when CI secrets exist)* | `Developer ID Application: ... ($APPLE_TEAM_ID)`, `--timestamp`, `CODE_SIGN_STYLE=Manual`, `DEVELOPMENT_TEAM=$APPLE_TEAM_ID` | Enabled (`--options runtime`, `ENABLE_HARDENED_RUNTIME=YES`) | Legacy macOS Keychain (`com.studylock.app.security`) with Team ID–anchored Designated Requirement — preserves existing Keychain items and eliminates repeat update ACL prompts | Eligible for `xcrun notarytool submit --wait`, `xcrun stapler staple`, and `spctl --assess` (`Notarized Developer ID`) |

---

## 3. CI Secret Handling & Security Rules

Supported optional GitHub Actions secrets:
- `DEVELOPER_ID_CERTIFICATE_P12_BASE64`
- `DEVELOPER_ID_CERTIFICATE_PASSWORD`
- `APPLE_TEAM_ID`
- `APPLE_ID`
- `APP_SPECIFIC_PASSWORD`

Security guarantees:
- **Temporary Ephemeral Keychain:** Developer ID `.p12` bytes and password are never committed, echoed, or bundled into `dist/`. When all 3 signing secrets (`DEVELOPER_ID_CERTIFICATE_P12_BASE64`, `DEVELOPER_ID_CERTIFICATE_PASSWORD`, `APPLE_TEAM_ID`) are non-empty, CI creates `$RUNNER_TEMP/studylock-signing.keychain-db` with a generated random password, sets partition list (`apple-tool:,apple:,codesign:`), builds and signs, and deletes both the keychain and `.p12` file in an `if: always()` cleanup step while restoring the runner's keychain search list.
- **Conditional Notarization:** Only runs when Developer ID signing succeeded **and** `APPLE_ID` + `APP_SPECIFIC_PASSWORD` + `APPLE_TEAM_ID` are set. Notarizes via `xcrun notarytool submit --wait`, staples ticket to `StudyLock.app` (`xcrun stapler staple`), validates (`xcrun stapler validate`, `spctl --assess --type execute --verbose=2 --ignore-cache`), and **re-packages** the stapled `.app` into the final release ZIP.
- **Honest Fallback:** Missing secrets never break CI and never emit false Developer ID or notarization claims; release metadata (`release-metadata-<tag>.json`) and generated release notes explicitly state the actual mode used.

---

## 4. Tag-Based Single-Source Versioning

- Base version lives in [`VERSION`](../VERSION) (`0.1.0`).
- [`project.yml`](../project.yml) wires `CFBundleShortVersionString` -> `$(MARKETING_VERSION)`, `CFBundleVersion` -> `$(CURRENT_PROJECT_VERSION)`, and `StudyLockReleaseTag` -> `$(STUDYLOCK_RELEASE_TAG)`.
- [`scripts/resolve-version.sh`](../scripts/resolve-version.sh) parses Git tags `vMAJOR.MINOR.PATCH[-prerelease]` (e.g., `v1.0.0-beta.1`):
  - `MARKETING_VERSION` = numeric `MAJOR.MINOR.PATCH` (`1.0.0`) for Apple `Info.plist` / `notarytool` compliance.
  - `BUILD_NUMBER` = numeric `CURRENT_PROJECT_VERSION` (`GITHUB_RUN_NUMBER` or `git rev-list --count HEAD`).
  - `RELEASE_TAG` = full tag (`v1.0.0-beta.1`); `IS_PRERELEASE=true` automatically whenever a `-prerelease` suffix is present.
- [`AppVersionInfo.swift`](../StudyLock/Core/System/AppVersionInfo.swift) reads `Bundle.main.infoDictionary` and exposes `AppVersionParser` (verified by unit tests in `ReleaseVersionTests`), displayed in `SettingsView`.

---

## 5. Implementation Stages & Verification Plan

1. **Stage 1 (Versioning & App Info):** Add `VERSION`, update `project.yml`, add `AppVersionInfo.swift`, display installed version/build in `SettingsView`, add `Tests/SystemTests/ReleaseVersionTests.swift`.
2. **Stage 2 (Scripts):** Implement `scripts/resolve-version.sh`, `scripts/verify-and-package-release.sh`, `scripts/generate-release-notes.sh`, and `scripts/local-signed-build.sh`.
3. **Stage 3 (Workflows):** Create `.github/workflows/release.yml` (`v*` tag push + `workflow_dispatch` dry run, gated strictly on passing tests) and align `.github/workflows/macos-ci.yml`.
4. **Stage 4 (Documentation):** Create `RELEASE_PROCESS.md`, `INSTALLATION.md`, `UPGRADE_GUIDE.md`, `UNINSTALLATION.md`, `RELEASE_CHECKLIST.md`, and update `MANUAL_VERIFICATION_CHECKLIST.md`, `BUILD_STATUS.md`, `ROADMAP.md`, and `README.md`.
5. **Stage 5 (CI & Dry-Run Verification):** Verify syntax locally (`bash -n`), push to `main`, verify `macos-ci.yml` passes all tests + Release packaging, trigger and verify `release.yml` via `workflow_dispatch` dry-run on `macos-26`, and deliver the 12-section Final Audit.
