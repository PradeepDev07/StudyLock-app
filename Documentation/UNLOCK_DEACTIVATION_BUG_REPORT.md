# StudyLock — Post-Unlock Restriction Deactivation Bug Report

---

## 1. Root Cause

Tracing the full Guardian unlock flow across `ActiveSessionView`, `GuardianAuthPromptSheet`, `AppCoordinator`, `SessionEngine`, `RestrictionEngine`, `RestrictionStateMachine`, `MacOSAppRestrictionProvider`, `LiveWorkspaceController`, and `WatchdogService` identified **four structural lifecycle & synchronization defects**:

1. **Pre-Deactivation Unlock & Masked Failure (`SessionEngine.completeActiveSession`):**
   - `SessionEngine` marked the SwiftData `StudySessionRecord` `.unlocked` (`SessionEngine.swift#L624-L629`) **before** deactivating restriction providers or disarming `WatchdogService`.
   - Any error thrown by `RestrictionEngine.deactivateRestrictions(...)` was swallowed for state progression: `SessionEngine` still forced `SessionStateMachine` to `.unlocked`, cleared `activeSession = nil`, and invoked `onSessionCompleted?(session)` (presenting `SessionCompletionView` as "Unlocked") while restrictions or kiosk presentation options remained active.
2. **Missing Explicit `.deactivationFailed` State & Short-Circuited Cleanup (`RestrictionStateMachine`, `RestrictionEngine`):**
   - `RestrictionEngine.deactivateRestrictions` previously returned early (`L282`) when `stateMachine.currentState == .inactive && !hasAnyActiveProvider()`, checking only `provider.isActive` while ignoring residual `workspace.isObserving`, `isKioskPresentationEngaged`, or non-empty `currentPresentationOptions`.
   - Failed deactivation reused `.recoveryRequired` instead of an explicit `.deactivationFailed` state distinguishing incomplete teardown from launch crash recovery.
3. **Unfenced Asynchronous `NSWorkspace` Observer Callbacks (`LiveWorkspaceController`, `MacOSAppRestrictionProvider`):**
   - `LiveWorkspaceController.startObserving` used `queue: nil` + asynchronous `Task { @MainActor in }` hops without an atomic epoch generation counter, allowing in-flight launch/activation notifications queued around teardown to execute after `stopObserving()` returned.
   - `MacOSAppRestrictionProvider` lacked an `activeActivationToken` and `isDeactivating` guard in its observer callbacks and `healthStatus()` verification of `workspace.isObserving`.
4. **Watchdog Disarm & Stray-Record Gaps (`SessionEngine`):**
   - `WatchdogService.disarm(...)` ran after SwiftData & restriction steps, and was skipped in the idempotent early return and stale-snapshot unlocked-record recovery path in `recoverOnLaunch()`.

---

## 2. Reproduction Steps

1. Configure Guardian password protection and App Guard authorization.
2. Start a `Strict Study` or `Balanced Study` session without Brave Browser (`com.brave.Browser`) in Allowed Applications.
3. Attempt to open Brave Browser during the active session (App Guard terminates/hides it).
4. Click **Cancel Session**, enter the valid Guardian password, and trigger unlock.
5. **Failure Mode Observed Before Fix:**
   - If `RestrictionEngine.deactivateRestrictions` threw (e.g., `setPresentationOptions` failure, `concurrentOperationInProgress`, or provider error), `SessionEngine` still switched the UI to `SessionCompletionView` ("Unlocked") while `MacOSAppRestrictionProvider` / presentation options / `recoveryStore` stayed active, continuing to block/disrupt apps.
   - If an `NSWorkspace.didLaunchApplicationNotification` / `didActivateApplicationNotification` Task was already queued across `Task { @MainActor }` or if Watchdog/`active_session.json` remained armed across rapid quit/restart, callbacks or stale recovery could continue affecting launches.

---

## 3. Relevant Source Files

- `StudyLock/Core/RestrictionEngine/RestrictionProvider.swift`
- `StudyLock/Core/RestrictionEngine/RestrictionStateMachine.swift`
- `StudyLock/Core/RestrictionEngine/RestrictionEngine.swift`
- `StudyLock/Core/SessionEngine/SessionEngine.swift`
- `StudyLock/Components/RestrictionStatusCard.swift`
- `StudyLock/App/RootContainerView.swift`
- `StudyLock/App/AppCoordinator.swift`
- `Tests/RestrictionEngineTests/RestrictionEngineAndSessionIntegrationTests.swift`
- `Tests/RestrictionEngineTests/GuardianUnlockDeactivationTests.swift`
- `Documentation/MANUAL_VERIFICATION_CHECKLIST.md`

---

## 4. Deactivation Timeline Before Fix

```text
GuardianAuthPromptSheet.submitPassword()
  -> SessionEngine.cancelActiveSession(guardianOutcome)
  -> SessionEngine.completeActiveSession(reason: .cancelledByUser)
     1. clockMonitor.stop()
     2. SwiftData session.state = .unlocked; persistenceService.save()   [WRONG: unlocked before cleanup]
     3. restrictionEngine.deactivateRestrictions(...)                   [Swallows error & skips if !isActive]
     4. stateMachine -> .guardianAuth -> .unlocked                      [Marks unlocked even on deactivation error]
     5. watchdogService?.disarm(...)                                    [Late; skipped on idempotent/crash paths]
     6. activeSession = nil; onSessionCompleted?(session)               [UI shows Completed/Unlocked prematurely]
  [Async queued NSWorkspace Task without generation check may still invoke onLaunch/onActivate]
```

---

## 5. Code Changes

1. **`LiveWorkspaceController` & `MacOSAppRestrictionProvider` ([`RestrictionProvider.swift`](../StudyLock/Core/RestrictionEngine/RestrictionProvider.swift)):**
   - Added `var isObserving: Bool { get }` on `WorkspaceControlling`.
   - Added monotonic `generation` counter in `WorkspaceObserverBox` (`beginGeneration`, `store(..., forGeneration:)`, `isActive(generation:)`, `removeAll()`) so any in-flight `Task { @MainActor }` notification callback from a stopped/replaced observer session drops cleanly before invoking `onLaunch`/`onActivate`.
   - Added `activeActivationToken: UUID`, `isDeactivating: Bool`, `hasResidualEnforcementState`, token verification in `enforceIfNeeded(for:expectedToken:)`, `healthStatus()` observer check, and `[UnlockTrace]` structured diagnostics (`os.Logger` without sensitive user info or credentials).
2. **`RestrictionLifecycleState` & `RestrictionEngine` ([`RestrictionStateMachine.swift`](../StudyLock/Core/RestrictionEngine/RestrictionStateMachine.swift), [`RestrictionEngine.swift`](../StudyLock/Core/RestrictionEngine/RestrictionEngine.swift), [`RestrictionStatusCard.swift`](../StudyLock/Components/RestrictionStatusCard.swift), [`RootContainerView.swift`](../StudyLock/App/RootContainerView.swift), [`AppCoordinator.swift`](../StudyLock/App/AppCoordinator.swift)):**
   - Added `.deactivationFailed` state (`"DEACTIVATION_FAILED"`) + transitions (`Active -> Deactivating -> Inactive | DeactivationFailed`).
   - Replaced `!hasAnyActiveProvider()` early return with `!hasAnyResidualEnforcementState()` and re-verified zero residual enforcement after all providers deactivate before entering `.inactive`.
3. **`SessionEngine` Atomic Unlock Ordering ([`SessionEngine.swift`](../StudyLock/Core/SessionEngine/SessionEngine.swift)):**
   - Stopped clock, recorded `pendingUnlockReason`, and disarmed `WatchdogService` cleanly on authorized/expired unlock (`re-arming` only if SwiftData completion save later throws).
   - Awaited/completed `try restrictionEngine.deactivateRestrictions(...)` **strictly before** marking SwiftData `.unlocked`, clearing `active_session.json`, reconciling stray locked records, transitioning `SessionStateMachine` to `.unlocked`, or firing `onSessionCompleted`.
   - Updated `retryPendingRestrictionCleanup()` to complete `pendingUnlockReason` cleanly once retry cleanup succeeds.
   - Disarmed `WatchdogService` on idempotent completion and already-unlocked snapshot reconciliation in `recoverOnLaunch()`.

---

## 6. Deactivation Timeline After Fix

```text
GuardianAuthPromptSheet.submitPassword() -> AppCoordinator.cancelActiveSession(outcome)
  -> SessionEngine.cancelActiveSession -> completeActiveSession(.cancelledByUser)
     1. clockMonitor.stop() & pendingUnlockReason = .cancelledByUser
     2. watchdogService?.disarm(...)
     3. restrictionEngine.deactivateRestrictions(.sessionCancelled)
        a. RestrictionStateMachine -> .deactivating
        b. MacOSAppRestrictionProvider: isDeactivating = true, activeActivationToken = nil,
           activeSnapshot = nil, isActive = false, workspace.stopObserving() [generation++],
           PresentationOptions = []
        c. BrowserRestrictionProvider: isActive = false, snapshot unlocked
        d. recoveryStore.clear() + verify !hasAnyResidualEnforcementState()
        e. Success -> .inactive | Failure -> .deactivationFailed (THROWS; unlock halted honestly)
     4. SwiftData session.state = .unlocked + reconcileDuplicateActiveRecords + save()
     5. snapshotStore.clear()
     6. SessionStateMachine -> .guardianAuth -> .unlocked
     7. activeSession = nil, pendingUnlockReason = nil, onSessionCompleted?(session)
```

---

## 7. Regression Tests Added & Updated

- [`Tests/RestrictionEngineTests/GuardianUnlockDeactivationTests.swift`](../Tests/RestrictionEngineTests/GuardianUnlockDeactivationTests.swift):
  - `testGuardianUnlockDeactivatesAppGuardStopsObserversDisarmsWatchdogAndAllowsBraveLaunch` (covers wrong password refusal, Brave `com.brave.Browser` & Slack blocking while active, Guardian unlock, immediate observer teardown, presentation option reset, Watchdog disarm, stale pre-unlock closure immunity, post-unlock Brave & Slack launch acceptance, and repeated Session #2 observer hygiene).
  - `testDeactivationFailureHaltsUnlockHonestlyAndWatchdogDoesNotReactivateUnlockedSession` (covers presentation option teardown failure entering `.deactivationFailed` without falsely claiming unlocked, observer stoppage, idempotent `retryPendingRestrictionCleanup()` completing unlock cleanly, and stale `active_session.json` relaunch staying unlocked & disarmed).
- [`Tests/RestrictionEngineTests/RestrictionEngineAndSessionIntegrationTests.swift`](../Tests/RestrictionEngineTests/RestrictionEngineAndSessionIntegrationTests.swift):
  - Updated `MockWorkspaceController` to track `startObserving` / `stopObserving` counts cleanly and updated `testProviderFailureRollsBackSessionAndDeactivationFailureEntersRecovery` for `.deactivationFailed` -> `retryPendingRestrictionCleanup()` recovery.

---

## 8. CI Status

- **Local Pre-Push Checks:** Design token audit, Swift brace/paren balance, and syntax verification ran cleanly in workspace.
- **macOS CI (`xcodebuild test` / ARM64 Build):** **Pending push & CI run** (committing/pushing from inside this sandbox environment is blocked by read-only `.git/index.lock` and offline network restrictions).

---

## 9. Manual Verification Status

**`IMPLEMENTED — MANUAL TEST REQUIRED`**
- Section 9 of [`Documentation/MANUAL_VERIFICATION_CHECKLIST.md`](MANUAL_VERIFICATION_CHECKLIST.md) details all 12 physical Mac checks (`Brave Browser`, second restricted app, Guardian unlock, Watchdog enabled/relaunch, StudyLock restart, subsequent locked session).

---

## 10. Remaining Limitations

- If an external application like Brave had already received `NSRunningApplication.terminate()` (Apple Event graceful quit) seconds before unlocking and macOS/Chromium itself is briefly finishing process shutdown (e.g., open profile lock dialog), StudyLock cannot force Apple's LaunchServices to skip macOS's own shutdown wait; however, StudyLock itself immediately stops all monitoring, hiding, presentation locks, and termination triggers prior to reporting `.unlocked`.
- Watchdog still remains subject to normal user-space boundaries (`kill -9` by an admin user outside normal unlock, `launchctl bootout`) documented in [`SECURITY_LIMITATIONS.md`](SECURITY_LIMITATIONS.md).
