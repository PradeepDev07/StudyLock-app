# StudyLock Upgrade Guide

Ordinary upgrades replace only `/Applications/StudyLock.app`. Your study environments, session history, Guardian credentials, integrity keys, and audit trail live outside the `.app` bundle and are preserved automatically.

---

## 1. Where StudyLock Stores Persistent State

| Data Type | Exact Location on macOS | Preserved During Upgrade? |
|---|---|---|
| **Application Bundle** | `/Applications/StudyLock.app` | Replaced cleanly |
| **SwiftData Store (Environments, Presets, History, Preferences)** | `~/Library/Application Support/StudyLock/StudyLock.store` (+ `-wal`, `-shm`) | **Yes** |
| **Active Session Snapshot** | `~/Library/Application Support/StudyLock/active_session.json` | **Yes** |
| **Restriction State & Consent** | `~/Library/Application Support/StudyLock/restriction_state.json`, `restriction_authorization.json` | **Yes** |
| **Rate Limiter & Audit Log** | `~/Library/Application Support/StudyLock/rate_limit_state.json`, `security_audit.json` | **Yes** |
| **macOS Login Keychain** | Service `com.studylock.app.security` (`guardian.password.v1`, `guardian.recovery.v1`, `integrity.hmac_key.v1`) | **Yes** |
| **Force-Quit Protection LaunchAgent** | `~/Library/LaunchAgents/com.studylock.watchdog.plist` (`com.studylock.watchdog`) | **Yes** (auto-installed for locked sessions) |
| **Saved Window State** | `~/Library/Saved Application State/com.studylock.app.savedState` | Safe to keep or auto-refreshed |

> [!NOTE]
> StudyLock does **not** store application data or credentials in `UserDefaults` (`~/Library/Preferences/com.studylock.app.plist`).

---

## 2. Recommended Clean Upgrade Procedure

1. **Finish or Unlock Active Sessions:** If a locked study session is active, let it finish or unlock/cancel it normally with Guardian authorization so no session timer expires unnoticed while upgrading.
2. **Quit StudyLock (`Cmd+Q`)** cleanly. (If the optional Watchdog was enabled, normal `applicationWillTerminate` disarms `watchdog_armed.flag` automatically.)
3. **Verify & Extract the New Release:**
   ```bash
   cd ~/Downloads
   shasum -a 256 -c StudyLock-*.zip.sha256
   ditto -x -k StudyLock-*.zip /Applications/
   ```
   *(Or drag the unzipped `StudyLock.app` into `/Applications/` and click **Replace**.)*
4. **If Upgrading an Ad-hoc Testing Build:** Clear quarantine (`xattr -cr /Applications/StudyLock.app`) if downloaded via browser.
5. **Launch `/Applications/StudyLock.app`:**
   - Verify **Settings > Recovery, Keychain & System Boundaries > Installed Build** shows the updated version/build (`v... (Build ...)`).
   - Confirm your Study Environments, Presets, History, and Audit Events remain intact.

---

## 3. Special Cases During Upgrade

### Upgrading Between Ad-hoc Builds (or Ad-hoc -> Developer ID)
- Legacy Keychain items (`com.studylock.app.security`) remain safely stored in your login Keychain.
- Because an ad-hoc build has no Apple Team ID anchor, its binary CDHash changes on upgrade. On first launch after replacing `/Applications/StudyLock.app`, macOS may display a Keychain access dialog for `StudyLock` — select **Allow** / **Always Allow** so `SessionIntegrityService` and `GuardianAuthorizationService` can verify `integrity.hmac_key.v1` and `guardian.password.v1` cleanly without triggering false integrity failures.
- Once both old and new versions share the same Developer ID Team ID (`com.studylock.app` + Team ID Designated Requirement), macOS preserves Keychain trust automatically without repeat prompts.

### Upgrading After a Crash or Unexpected Termination
If StudyLock crashed during an active session and you upgrade before relaunching:
- On next launch, `SessionEngine.recoverOnLaunch()` reads `StudyLock.store` and `active_session.json`, verifies `SessionIntegrityManifest` with your existing Keychain `integrity.hmac_key.v1`, restores the active countdown (or completes it if elapsed while closed), and reconciles any leftover `restriction_state.json`.
- If the previous `.app` lived outside `/Applications/`, start one study session after moving to `/Applications/StudyLock.app`. The LaunchAgent plist is rewritten automatically for each locked session and relaunches by bundle identifier, with the recorded app path as a fallback.
