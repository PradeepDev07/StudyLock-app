# StudyLock Release Checklist

Complete this checklist for every tagged release (`vMAJOR.MINOR.PATCH` or `vMAJOR.MINOR.PATCH-prerelease`).

---

## 1. Pre-Tag Verification
- [ ] All intended changes are merged to `main` and working tree is clean (`git status -s`).
- [ ] [`VERSION`](../VERSION) reflects the baseline stream version and no stray local certificates/`.p12` files exist in the repo.
- [ ] `StudyLock macOS CI` (`.github/workflows/macos-ci.yml`) is **green** on `HEAD` with `0` Swift compiler warnings and `0` failed/skipped tests.
- [ ] Release workflow dry-run (`Actions > StudyLock Release > Run workflow`) succeeded and produced verified artifacts.

## 2. Signing & Notarization Check (Before Tagging)
- [ ] Confirm expected mode for this release:
  - **Public / External Distribution:** Confirm `DEVELOPER_ID_CERTIFICATE_P12_BASE64`, `DEVELOPER_ID_CERTIFICATE_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_ID`, and `APP_SPECIFIC_PASSWORD` are configured in GitHub Secrets.
  - **Personal / Internal Ad-hoc Testing Release:** Confirm release notes explicitly state **Ad-hoc Signed Testing Build (Not Notarized)**.

## 3. Tag & Automated GitHub Release Gate
- [ ] Push tag (`git tag -a vX.Y.Z[-beta.N] -m "..." && git push origin vX.Y.Z[-beta.N]`).
- [ ] Verify `.github/workflows/release.yml` finishes with **Success**:
  - [ ] Full `StudyLockTests` suite ran and passed before packaging.
  - [ ] `Build Release ARM64` built `arm64` Release configuration (`MACOSX_DEPLOYMENT_TARGET=15.0`).
  - [ ] `lipo -archs` returned `arm64` only.
  - [ ] `Info.plist` (`CFBundleShortVersionString`, `CFBundleVersion`, `StudyLockReleaseTag`) matched resolved version.
  - [ ] `codesign --verify --deep --strict --verbose=2` passed.
  - [ ] Ephemeral keychain cleanup step completed (`if: always()`).
  - [ ] If Developer ID + notarization secrets were enabled: `notarytool` returned `Accepted`, `xcrun stapler validate` succeeded, `spctl --assess` accepted `Notarized Developer ID`, and stapled `.app` was re-zipped.
  - [ ] ZIP extraction validation (`ditto -x -k`) passed and `.sha256` + `release-metadata-<tag>.json` attached cleanly to the GitHub Release.
  - [ ] Prerelease flag matches tag (`-beta.N` / `-rc.N` -> prerelease `true`).

## 4. Post-Release Manual Mac Verification (`MacBookAir10,1`, macOS 26.6.2)
- [ ] Download `StudyLock-<tag>-arm64.zip` and `StudyLock-<tag>-arm64.zip.sha256` from the GitHub Release page.
- [ ] Verify checksum: `shasum -a 256 -c StudyLock-<tag>-arm64.zip.sha256`.
- [ ] Verify fresh install and upgrade install using Section 7 of [MANUAL_VERIFICATION_CHECKLIST.md](MANUAL_VERIFICATION_CHECKLIST.md).
- [ ] Update `BUILD_STATUS.md` if needed after manual verification sign-off.
