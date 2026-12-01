# StudyLock Architecture

## Architectural Pattern
StudyLock uses a **Modular MVVM + Core Engines** architecture compiled under **Swift 6.0** strict concurrency:
- **`Models/`**: SwiftData `@Model` entities and `Sendable` domain enums (`StrictnessLevel`, `SessionState`).
- **`Core/`**: Isolated, unit-testable engines (`SessionEngine`, `Security`, `Persistence`, `Restrictions`) decoupled from SwiftUI views.
- **`DesignSystem/` & `Components/`**: Shared color tokens, typography, spacing, button styles, and reusable macOS components.
- **`Features/`**: Screen-focused SwiftUI views and `@Observable @MainActor` state consumers.
- **`App/`**: `StudyLockApp`, `AppDelegate` (quit interception & lifecycle hooks), and `AppCoordinator`.

## Session State Machine
```
IDLE ──▶ CONFIGURING ──▶ STARTING ──▶ ACTIVE_LOCKED
 ▲                                      │         │
 │                                      ▼         ▼
 └──────────── UNLOCKED ◀─────── GUARDIAN_AUTH   EXPIRED ──▶ UNLOCKED
```
Invalid transitions (e.g., `ACTIVE_LOCKED -> CONFIGURING`, `ACTIVE_LOCKED -> IDLE`, or `ACTIVE_LOCKED -> UNLOCKED` directly) are explicitly rejected by `SessionStateMachine`.

## Persistence & Recovery Design
- **SwiftData Store:** Persists `StudySessionRecord`, `SessionPreset`, `AllowedApplicationItem`, `AllowedWebsiteRule`, and `AppPreferences` in `~/Library/Application Support/StudyLock/`.
- **Atomic Lock Snapshot (Phase 2/4):** `active_lock.json` + HMAC-SHA256 signature updated atomically on lock transitions so crashes, `1-minute` idle sleeps, and `5:00 AM` daily shutdowns recover deterministically.
- **Secrets (Phase 4):** Guardian password verifier, Recovery Key verifier, and HMAC key stored in the Legacy macOS Keychain (`Security.framework`).
