# Safely Uninstalling StudyLock

Follow these steps in order so restrictions, optional LaunchAgents, and Keychain state are cleaned up without leaving background items or orphaned processes.

---

## Step 1 — End Any Locked Session & Remove Force-Quit Protection (Recommended)

1. Open **StudyLock**.
2. If a study session is active, allow it to complete or end it cleanly (entering your Guardian password if configured) so all restrictions deactivate cleanly. The session-only force-quit LaunchAgent is removed automatically when the session ends.
3. If you opted into **Keep LaunchAgent installed between sessions**, go to **Settings > Force-Quit Protection (LaunchAgent)** and click **Disable & Remove Watchdog Plist**.
4. Quit StudyLock (`Cmd+Q`).

*(If the LaunchAgent is still installed and StudyLock is already closed/removed, unload it manually in Terminal:)*
```bash
launchctl bootout "gui/$(id -u)/com.studylock.watchdog" 2>/dev/null || true
rm -f ~/Library/LaunchAgents/com.studylock.watchdog.plist
rm -f ~/Library/Application\ Support/StudyLock/watchdog_armed.flag
```

---

## Step 2 — Remove the Application Binary Only (Preserves User Data)

To remove just the app while keeping your Study Environments, History, Audit Log, and Guardian credentials for future reinstalls:
```bash
rm -rf /Applications/StudyLock.app
```

---

## Step 3 — Full Data & Keychain Removal (Optional — Complete Wipe)

If you want to permanently erase all local StudyLock configuration, history, audit events, and Keychain credentials:

1. Remove Application Support and saved UI state:
   ```bash
   rm -rf ~/Library/Application\ Support/StudyLock
   rm -rf ~/Library/Saved\ Application\ State/com.studylock.app.savedState
   ```
2. Delete StudyLock's Legacy macOS Keychain credentials (`service = com.studylock.app.security`):
   ```bash
   for acct in guardian.password.v1 guardian.recovery.v1 integrity.hmac_key.v1; do
     security delete-generic-password -s "com.studylock.app.security" -a "$acct" 2>/dev/null || true
   done
   ```
   *(Or open **Keychain Access.app**, search `com.studylock.app.security`, and delete the 3 entries manually.)*
3. Verify cleanup:
   ```bash
   launchctl list | grep studylock || echo "No LaunchAgent loaded"
   ls -la ~/Library/Application\ Support/StudyLock 2>/dev/null || echo "Application Support removed"
   ```
