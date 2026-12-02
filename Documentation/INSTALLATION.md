# Installing StudyLock

**Requirements:** Apple Silicon Mac (`arm64`), `macOS 15.0` or later.

---

## 1. Download & Verify Checksum

Download `StudyLock-<tag>-arm64.zip` and `StudyLock-<tag>-arm64.zip.sha256` from the GitHub Release (or `StudyLock-arm64.zip` from CI artifacts).

Verify integrity before extracting:
```bash
cd ~/Downloads
shasum -a 256 -c StudyLock-*.zip.sha256
```
Expected output: `StudyLock-<tag>-arm64.zip: OK`.

---

## 2. Install to `/Applications`

1. Extract cleanly (Finder double-click or Terminal):
   ```bash
   ditto -x -k StudyLock-*.zip /Applications/
   ```
2. If extracting via Finder, drag `StudyLock.app` into `/Applications/`. Running from `/Applications/` prevents macOS App Translocation and ensures any optional Watchdog LaunchAgent uses a stable path.

---

## 3. First Launch & Gatekeeper

Follow the section matching the release notes of the archive you downloaded:

### A. Notarized Developer ID Releases
Double-click `/Applications/StudyLock.app`. macOS Gatekeeper validates the stapled notarization ticket automatically.

### B. Ad-hoc Testing Builds (Non-Notarized)
macOS Gatekeeper quarantines downloaded archives without a Developer ID signature:
1. Attempt to open `/Applications/StudyLock.app` once and dismiss the initial Gatekeeper notice.
2. Open **System Settings > Privacy & Security**, scroll to **Security**, and click **Open Anyway**, **or** clear quarantine explicitly in Terminal:
   ```bash
   xattr -cr /Applications/StudyLock.app
   open /Applications/StudyLock.app
   ```

---

## 4. First-Run Permissions & Keychain Expectations

- **Onboarding & Starter Environments:** Launches automatically on fresh install and seeds `Programming Study`, `Mathematics Study`, and `Browser-Focused Reading`.
- **App Guard Authorization (`NSWorkspace`):** Requested explicitly in **Settings** or before starting `Balanced Study` / `Strict Study` sessions. No background monitoring occurs without your consent.
- **Legacy Keychain ACL Prompts (Ad-hoc Builds):** When configuring Guardian Protection on ad-hoc builds, macOS may prompt you to allow `StudyLock` to access `com.studylock.app.security` in your login Keychain. Choose **Allow** (or **Always Allow** for that binary).
- **Stronger Personal Protection:** See [SECURITY_MODEL.md](SECURITY_MODEL.md) and [SECURITY_LIMITATIONS.md](SECURITY_LIMITATIONS.md) for using a Standard (non-admin) macOS account alongside Screen Time.
