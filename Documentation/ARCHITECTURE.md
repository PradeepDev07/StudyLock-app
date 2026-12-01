# StudyLock Architecture

## Architectural Pattern
StudyLock uses a **Modular MVVM + Core Engines** architecture compiled under **Swift 6.0** (`SWIFT_STRICT_CONCURRENCY: complete`, deployment target `macOS 15.0`, `arm64`):

- **`App/`**:
  - `StudyLockApp`: `@main` SwiftUI entry initializing `PersistenceContainer` (with in-memory fallback + error surfacing) and `SeedDataProvider`.
  - `AppDelegate`: `NSApplicationDelegate` intercepting normal quit (`applicationShouldTerminate`) when `coordinator.isSessionLocked` is true.
  - `AppCoordinator`: `@MainActor @Observable` coordinator owning `SessionStateMachine`, `SessionConfigurationDraft`, active sidebar `AppNavigationSection`, `lastErrorMessage`, and persistence save helpers.
  - `RootContainerView`: `NavigationSplitView` shell routing onboarding and all feature views plus storage/error/quit-blocked alerts.
- **`Models/`**:
  - `DomainEnums.swift`: `StrictnessLevel`, `AppearancePreference`, `SessionEndReason`.
  - `PersistenceModels.swift`: SwiftData `@Model` entities (`SessionPreset`, `StudySessionRecord`, `AppPreferences`) and `SessionRecordValidationError`.
  - `SessionConfigurationModels.swift`: `Sendable` `Codable` structs (`AllowedApplicationEntry`, `AllowedWebsiteEntry`, `SessionConfigurationDraft`) and `CodableDataHelper`.
- **`Core/`**:
  - `SessionEngine/`: `SessionState`, `SessionTransitionError`, `SessionTransitionRecord`, and `SessionStateMachine`.
  - `Persistence/`: `PersistenceContainer` (supports `~/Library/Application Support/StudyLock/StudyLock.store`, custom `storeURL`, and `inMemory` mode) and `SeedDataProvider` (seeds default `AppPreferences` and 4 built-in presets idempotently).
- **`DesignSystem/` & `Components/`**:
  - `StudyLockTheme`, `StudyLockTypography`, `StudyLockSpacing`, `StudyLockButtonStyles`, `CardContainer`, `EmptyStateView`, `MetricTileView`, and `StatusBadge`.
- **`Features/`**:
  - `Onboarding/OnboardingView.swift`
  - `Dashboard/DashboardView.swift`
  - `SessionSetup/SessionSetupView.swift`
  - `Presets/PresetsOverviewView.swift`
  - `History/HistoryView.swift`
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
- `IDLE -> CONFIGURING` or `IDLE -> STARTING`
- `CONFIGURING -> IDLE` or `CONFIGURING -> STARTING`
- `STARTING -> CONFIGURING` or `STARTING -> ACTIVE_LOCKED`
- `ACTIVE_LOCKED -> EXPIRED` or `ACTIVE_LOCKED -> GUARDIAN_AUTH`
- `EXPIRED -> UNLOCKED`
- `GUARDIAN_AUTH -> ACTIVE_LOCKED` or `GUARDIAN_AUTH -> UNLOCKED` (requires `guardianVerified: true`)
- `UNLOCKED -> IDLE` or `UNLOCKED -> CONFIGURING`

All other transitions are explicitly rejected with `SessionTransitionError.invalidTransition`.

## Persistence & Recovery Design
- **SwiftData Store (Implemented in Phase 1):** Persists `StudySessionRecord`, `SessionPreset`, and `AppPreferences` in `~/Library/Application Support/StudyLock/StudyLock.store`. `AllowedApplicationEntry` and `AllowedWebsiteEntry` arrays are JSON-encoded via `CodableDataHelper` inside SwiftData `Data` properties.
- **Atomic Lock Snapshot (Planned Phase 2/4):** `active_lock.json` + HMAC-SHA256 signature updated atomically on lock transitions so crashes, `1-minute` idle sleeps, and `5:00 AM` daily shutdowns recover deterministically.
- **Secrets (Planned Phase 4):** Guardian password verifier, Recovery Key verifier, and HMAC key stored in the Legacy macOS Keychain (`Security.framework`).
