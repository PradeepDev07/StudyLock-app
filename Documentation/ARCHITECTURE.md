# StudyLock Architecture

## Architectural Pattern
StudyLock uses a **Modular MVVM + Core Engines** architecture compiled under **Swift 6.0** (`SWIFT_STRICT_CONCURRENCY: complete`, deployment target `macOS 15.0`, `arm64`):

- **`App/`**:
  - `StudyLockApp`: `@main` SwiftUI entry initializing `PersistenceContainer` (with in-memory fallback + combined storage/seed error surfacing), `SwiftDataSessionPersistenceService`, `SessionEngine`, `AppCoordinator` (triggering `performLaunchRecovery()`), and `SystemLifecycleMonitor`.
  - `AppDelegate`: `NSApplicationDelegate` intercepting normal quit (`applicationShouldTerminate`) when `coordinator.isSessionLocked` is true (Phase 2 dev quit notice; Phase 4 adds Guardian password auth) and invoking idempotent `handleAppWillTerminate()`.
  - `AppCoordinator`: `@MainActor @Observable` coordinator owning `SessionEngine`, `SessionConfigurationDraft`, active sidebar `AppNavigationSection`, unified error presentation (`displayedErrorMessage`, `canRetryPendingCompletion`, `retryPendingCompletion()`, `dismissError()`), single-presentation completion routing (`onSessionCompleted`), and persistence save helpers.
  - `RootContainerView`: `NavigationSplitView` shell routing onboarding and all feature views plus storage, session error (with retry action), quit-blocked, and recovery notice alerts.
- **`Models/`**:
  - `DomainEnums.swift`: `StrictnessLevel`, `AppearancePreference`, `SessionEndReason`.
  - `PersistenceModels.swift`: SwiftData `@Model` entities (`SessionPreset`, `StudySessionRecord`, `AppPreferences`) and `SessionRecordValidationError`.
  - `SessionConfigurationModels.swift`: `Sendable` `Codable` structs (`AllowedApplicationEntry`, `AllowedWebsiteEntry`, `SessionConfigurationDraft`), `DevelopmentDurationOption` (10s/30s/60s dev testing), and `CodableDataHelper` (`encodeStrict` + logged fallback decode).
- **`Core/`**:
  - `SessionEngine/`:
    - `SessionState`, `SessionTransitionError`, `SessionTransitionRecord`, and `SessionStateMachine`.
    - `ClockSource` (`SystemClockSource` backed by `Date`, `mach_continuous_time()`, and `kern.bootuuid`) and pure `SessionTimingCalculator`.
    - `SessionClockMonitor`: `@MainActor` single-task periodic tick coordinator with `TaskCancellationBox` safe `deinit`.
    - `SessionEngine`: `@MainActor @Observable` lifecycle, persistence/snapshot rollback, throttled auto-completion retry (`15s` cooldown + explicit retry), `DashboardMetrics`, and deterministic launch recovery (`recoverOnLaunch()`).
    - `SessionEngineErrors` & `DurationFormatting`.
  - `System/`:
    - `SystemLifecycleMonitor`: bridges `NSWorkspace.willSleepNotification`, `NSWorkspace.didWakeNotification`, `NSApplication.didBecomeActiveNotification`, and `NSApplication.willTerminateNotification` synchronously onto `@MainActor` when posted on the main thread.
  - `Persistence/`:
    - `PersistenceContainer` (`~/Library/Application Support/StudyLock/StudyLock.store`, custom `storeURL`, and `inMemory` mode).
    - `SwiftDataSessionPersistenceService` (`SessionPersistenceProviding`).
    - `ActiveSessionSnapshotStore`: versioned (`schemaVersion == 1`) atomic JSON snapshot (`active_session.json`) with validation and corruption handling.
    - `SeedDataProvider`: idempotently seeds default `AppPreferences` and 4 built-in presets.
- **`DesignSystem/` & `Components/`**:
  - `StudyLockTheme`, `StudyLockTypography`, `StudyLockSpacing`, `StudyLockButtonStyles`, `CardContainer`, `EmptyStateView`, `MetricTileView`, and `StatusBadge`.
- **`Features/`**:
  - `Onboarding/OnboardingView.swift`
  - `Dashboard/DashboardView.swift` (active session resume banner, real `DashboardMetrics`, presets, recent sessions)
  - `SessionSetup/SessionSetupView.swift` (configuration, validation, `Coming Later` scheduled-start notice, `DEV / TESTING ONLY` 10s/30s/60s disclosure)
  - `ActiveSession/ActiveSessionView.swift` (`ActiveSessionContainerView`, live `ActiveSessionView`)
  - `ActiveSession/SessionCompletionView.swift`
  - `Presets/PresetsOverviewView.swift`
  - `History/HistoryView.swift` (deduplicated SwiftData history + `DashboardMetrics`)
  - `Browser/BrowserPhasePreviewView.swift` (Phase 3 placeholder)
  - `Settings/SettingsView.swift`

## Session State Machine
```
IDLE ──▶ CONFIGURING ──▶ STARTING ──▶ ACTIVE_LOCKED
 ▲           │   ▲           │          │         │
 │           ▼   │           │          ▼         ▼
 │          IDLE └───────────┘    GUARDIAN_AUTH   EXPIRED ──▶ UNLOCKED
 │                                      │                        │
 └──────────────────────────────────────┴────────────────────────┘
```
All transitions are validated by `SessionStateMachine`; early unlock from `GUARDIAN_AUTH` requires `guardianVerified: true`.

## Persistence & Recovery Design
- **SwiftData Store:** Persists `StudySessionRecord`, `SessionPreset`, and `AppPreferences` in `~/Library/Application Support/StudyLock/StudyLock.store`. `StudySessionRecord.create` strictly validates JSON encoding via `CodableDataHelper.encodeStrict`.
- **Atomic Active Session Snapshot (`active_session.json`):** Written atomically via `ActiveSessionSnapshotStore` on session start, `willSleep`, `willTerminate`, and snapshotless record recovery; cleared on completion. Launch recovery handles active restoration, expired-while-closed auto-completion, missing SwiftData records, stale snapshots, corrupted/unsupported snapshots, missing `startedAt`, duplicate active record reconciliation, and error surfacing. (HMAC-SHA256 snapshot signing arrives in Phase 4.)
- **Secrets (Planned Phase 4):** Guardian password verifier, Recovery Key verifier, and HMAC key stored in the Legacy macOS Keychain (`Security.framework`).
