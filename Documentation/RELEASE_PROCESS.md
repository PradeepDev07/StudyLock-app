# StudyLock Release Process

This document describes StudyLock's end-to-end release engineering workflow, signing tiers, optional GitHub Actions secrets, tag-based versioning, and troubleshooting steps.

---

## 1. Signing Modes

| Mode | When Used | Hardened Runtime | Keychain & Gatekeeper Behavior |
|---|---|---|---|
| **Ad-hoc Testing Mode** | Default when CI distribution secrets are absent | Off | Legacy macOS Keychain (`com.studylock.app.security`); CDHash changes across builds (macOS may prompt once per update for Keychain ACL); requires Gatekeeper approval on first launch |
| **Locally Signed Testing Mode** | Developer builds locally via `./scripts/local-signed-build.sh --identity "<Cert>"` | Optional | Stable Designated Requirement on that local Mac; eliminates repeat Keychain ACL prompts across local rebuilds |
| **Developer ID + Notarization Mode** | Automatic in `.github/workflows/release.yml` when distribution secrets exist | On (`--options runtime`) | Team ID–anchored Designated Requirement + Apple notarization & stapled ticket (`spctl --assess` accepted out of the box) |

---

## 2. Optional GitHub Actions Secrets (Developer ID & Notarization)

StudyLock's CI remains completely usable without secrets (automatically falling back to clearly labeled **Ad-hoc Testing Mode**). When ready for Developer ID distribution, configure these **Repository Secrets** in GitHub Settings > Secrets and variables > Actions:

| Secret Name | Required For | Notes |
|---|---|---|
| `DEVELOPER_ID_CERTIFICATE_P12_BASE64` | Developer ID Signing | `base64 -i DeveloperIDApplication.p12 \| pbcopy` (never commit `.p12` files to Git) |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Developer ID Signing | Export password protecting the `.p12` archive |
| `APPLE_TEAM_ID` | Developer ID Signing & Notarization | 10-character Apple Developer Team ID |
| `APPLE_ID` | Apple Notarization | Apple ID email authorized for `notarytool` |
| `APP_SPECIFIC_PASSWORD` | Apple Notarization | App-specific password generated at `appleid.apple.com` |

CI isolates `.p12` and `notarytool` credentials inside an ephemeral per-run keychain (`$RUNNER_TEMP/studylock-signing.keychain-db`) protected with a random password and always deleted in an `if: always()` cleanup step. Secrets are never printed or written into artifacts.

---

## 3. Single-Source Versioning Rules

- Base version for non-tagged branch builds lives in [`VERSION`](../VERSION) (`0.1.0`).
- [`project.yml`](../project.yml) binds `CFBundleShortVersionString` -> `$(MARKETING_VERSION)`, `CFBundleVersion` -> `$(CURRENT_PROJECT_VERSION)`, and `StudyLockReleaseTag` -> `$(STUDYLOCK_RELEASE_TAG)`.
- Git tags must match `vMAJOR.MINOR.PATCH` or `vMAJOR.MINOR.PATCH-prerelease` (e.g. `v1.0.0-beta.1`):
  - **Marketing Version (`CFBundleShortVersionString`):** numeric `MAJOR.MINOR.PATCH` (`1.0.0`) for Apple `Info.plist` and `notarytool` compatibility.
  - **Build Number (`CFBundleVersion`):** numeric GitHub Actions run number (or `git rev-list --count HEAD` locally).
  - **Prerelease Detection:** any tag containing `-<channel>` automatically marks the GitHub Release as `--prerelease`.

---

## 4. Dry-Run vs Publishing a Release

### Dry-Run Without Creating a Git Tag
Run **Actions > StudyLock Release > Run workflow** (`workflow_dispatch`) and pass `tag_name` (for example, `v1.0.0-beta.1`). This runs the complete test suite, builds Release `arm64`, applies configured signing, packages ZIP + `.sha256` + `release-metadata-<tag>.json`, and uploads workflow artifacts **without** publishing a public GitHub Release.

### Publishing a Tagged Release
1. Ensure `main` is green on `StudyLock macOS CI` and complete pre-release items in [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md).
2. Create and push an annotated Git tag on the verified commit:
   ```bash
   git tag -a v1.0.0-beta.1 -m "StudyLock v1.0.0-beta.1"
   git push origin v1.0.0-beta.1
   ```
3. `.github/workflows/release.yml` automatically:
   - Resolves version metadata via `./scripts/resolve-version.sh`
   - Runs the entire `StudyLockTests` suite (aborts immediately if any test fails)
   - Builds `Release` `arm64`
   - Signs cleanly (`Developer ID` + Hardened Runtime when secrets exist, else `Ad-hoc`)
   - Conditionally runs `xcrun notarytool submit --wait`, `xcrun stapler staple`, `xcrun stapler validate`, and `spctl --assess` (then re-packages the stapled `.app`)
   - Validates `lipo -archs`, `Info.plist` fields, `codesign --verify --deep --strict`, ZIP extraction integrity, and `shasum -a 256`
   - Publishes the GitHub Release attaching `StudyLock-<tag>-arm64.zip`, `StudyLock-<tag>-arm64.zip.sha256`, and `release-metadata-<tag>.json`.
