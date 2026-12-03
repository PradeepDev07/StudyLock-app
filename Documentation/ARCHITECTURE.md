# StudyLock Architecture

## Architectural Pattern
StudyLock uses a **Modular MVVM + Core Engines** architecture compiled under **Swift 6.0** (`SWIFT_STRICT_CONCURRENCY: complete`, deployment target `macOS 15.0`, `arm64`):

- **`App/`**:
  - `StudyLockApp`: `@main` SwiftUI entry initializing `PersistenceContainer` (`StudyEnvironmentEntity`, `SessionPreset`, `StudySessionRecord`, `AppPreferences`), `SwiftDataSessionPersistenceService`, `SwiftDataStudyEnvironmentRepository`, `BrowserController`, `RestrictionEngine`, `SessionEngine`, `AppCoordinator` (running `performLaunchRecovery()`), and `SystemLifecycleMonitor`.
  - `AppDelegate`: `NSApplicationDelegate` intercepting normal quit (`applicationShouldTerminate`) while `coordinator.isSessionLocked` is true and invoking idempotent `handleAppWillTerminate()`.
  - `AppCoordinator`: `@MainActor @Observable` coordinator owning `SessionEngine`, `RestrictionEngine`, the shared `BrowserController`, `StudyEnvironmentProviding`, `ApplicationCatalogService`, and unified error/recovery presentation.
  - `RootContainerView`: `NavigationSplitView` shell routing Dashboard, Active Session, Session Setup, Study Environments, Presets, Study Browser, History, and Settings plus App Guard authorization, quit interception, recovery, and error alerts.
- **`Models/`**:
  - `DomainEnums.swift`: `StrictnessLevel`, `AppearancePreference`, `SessionEndReason` (including `.cancelledByUser`).
  - `PersistenceModels.swift`: SwiftData `@Model` entities (`StudyEnvironmentEntity`, `SessionPreset`, `StudySessionRecord` with immutable `environmentSnapshotData`, `AppPreferences`).
  - `SessionConfigurationModels.swift`: `Sendable` `Codable` structs (`AllowedApplicationEntry`, `AllowedWebsiteEntry`, `SessionConfigurationDraft`), `DevelopmentDurationOption`, and `CodableDataHelper`.
- **`Core/StudyEnvironment/`**:
  - `StudyEnvironmentModels.swift`: `StudyEnvironmentConfiguration`, `BrowserSettings`, `StudyEnvironmentValidationError`.
  - `StudyEnvironmentRepository.swift`: `SwiftDataStudyEnvironmentRepository` (create, rename, edit, duplicate, delete with last-environment guard, set default).
  - `ApplicationCatalogService.swift`: Installed macOS `.app` discovery, `NSOpenPanel` picker, LaunchServices relocation/missing bundle validation, icon resolution, duplicate/self guards.
  - `WebsiteNormalization.swift` & `WebsiteAllowlistMatcher.swift`: Strict URL/host parsing, Punycode/IDN normalization, IPv4/IPv6 detection, and DNS label-boundary matching (`.exactOnly`, `.exactAndWWW`, `.includeSubdomains`).
  - `EnvironmentSnapshot.swift`: Immutable, versioned (`schemaVersion = 1`) start-time environment capture.
- **`Features/BrowserV2/`**:
  - `BrowserController`: Sole observable owner of browser state and the stable per-tab `WKWebView`; owns explicit create, attach, detach, restore, and dispose operations.
  - `BrowserWebViewContainer` & `BrowserWebViewCoordinator`: Dedicated `NSViewRepresentable` and stable WebKit delegate integration; delegate events update the controller and repeated SwiftUI updates do not issue loads.
  - `BrowserNavigationValidator`: Pure HTTP/HTTPS, allowlist, redirect, subframe, popup, and address-input validation reused by the navigation decision layer.
  - `StudyBrowserRootView`: Toolbar, address entry, loading/error/blocked/empty states, and a single persistent WebKit content branch across sidebar and fullscreen transitions.
  - Idle preview configuration is ignored while an immutable `EnvironmentSnapshot` is installed for a session; `BrowserRestrictionProvider` installs and clears that snapshot without changing App Guard.
- **`Core/RestrictionEngine/`**:
  - `RestrictionCapability.swift`: `RestrictionCapabilityInspector` evaluating real macOS API support vs `.unsupported` / `.requiresEntitlement` capabilities.
  - `RestrictionAuthorizationManager.swift`: Explicit App Guard consent, denial/cancellation/revocation handling, and persisted state (`restriction_authorization.json`).
  - `RestrictionPolicy.swift`: `Strict Study`, `Balanced Study`, `Browser-Focused Study`, and `Custom` policies mapped directly to real mechanisms.
  - `RestrictionStateMachine.swift`: Validated restriction lifecycle FSM (`inactive`..`failed`).
  - `RestrictionProvider.swift`: `BrowserRestrictionProvider`, `MacOSAppRestrictionProvider` (unsandboxed `NSWorkspace` App Guard + protected OS safe-list + foreground `PresentationOptions`), and `WorkspaceControlling`. App Guard remains independent of WebKit lifecycle.
  - `RestrictionRecoveryStore.swift`: Atomic JSON `restriction_state.json` persistence for crash/restart reconciliation.
  - `RestrictionEngine.swift`: Transactional activation/rollback, idempotent deactivation, authorization revocation handling, and truthful `RestrictionStatusSummary`.
- **`Core/SessionEngine/` & `Core/Persistence/` & `Core/System/`**:
  - `SessionEngine`, `SessionStateMachine`, `ClockSource`, `SessionClockMonitor`, `SystemLifecycleMonitor`, `ActiveSessionSnapshotStore` (v2 with v1 migration), `PersistenceContainer`, `SwiftDataSessionPersistenceService`, `SeedDataProvider`.
- **`Features/` & `Components/` & `DesignSystem/`**:
  - `StudyEnvironmentsView`, `StudyBrowserRootView`, `SessionSetupView`, `ActiveSessionView`, `SessionCompletionView`, `DashboardView`, `PresetsOverviewView`, `HistoryView`, `SettingsView`, `OnboardingView`, `AllowlistEditorComponents`, `RestrictionStatusCard`.

## Session + Restriction Lifecycle
```
Validate Draft & Environment
  ──▶ Capture Immutable EnvironmentSnapshot
  ──▶ RestrictionEngine (Capabilities + Auth + Activate Providers + Save restriction_state.json)
  ──▶ Persist SwiftData StudySessionRecord + ActiveSessionSnapshot (v2)
  ──▶ SessionStateMachine -> ACTIVE_LOCKED + Start Clock
```
If SwiftData or snapshot persistence fails after restriction activation, `SessionEngine` rolls back `RestrictionEngine` immediately. On completion, expiration, cancellation, or stale-state recovery, `RestrictionEngine.deactivateRestrictions` runs idempotently and clears `restriction_state.json`.
