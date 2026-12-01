# StudyLock Security Model

StudyLock enforces a **4-layer security model** tailored to a personally administered Apple Silicon Mac (`macOS 26.6.2`).

## Layer 1 — App-Level Enforcement
- Explicit state machine preventing edits or casual cancellation during `ACTIVE_LOCKED`.
- Quit interception (`NSApplicationDelegate.applicationShouldTerminate`) + disabled sudden/automatic termination in `Info.plist`.
- Built-in `WKWebView` domain/subdomain allow-list checking every main-frame navigation, server redirect, popup (`createWebViewWith`), and non-HTTP(S) scheme.
- Unsandboxed `NSWorkspace` App Guard terminating or hiding unapproved GUI applications (including unapproved external browsers such as Safari, Chrome, Firefox, Arc, Brave, Edge, and `Comet`), while protecting critical macOS system processes via a hardcoded safe-list.
- Optional Strict Single-App Focus mode using `NSApplication.PresentationOptions` (`.hideDock`, `.disableProcessSwitching`, `.disableForceQuit`, `.disableSessionTermination`).
- Guardian password + 24-character Recovery Key hashed with PBKDF2-HMAC-SHA256 and rate-limited with persisted exponential backoff.

## Layer 2 — System-Level Mechanisms
- `~/Library/LaunchAgents/com.studylock.watchdog.plist` using `KeepAlive` (`PathState`) to automatically relaunch StudyLock if terminated while locked, remaining dormant when idle.
- Optional native **System Settings > Screen Time** configured manually by the Guardian.

## Layer 3 — Account-Level Separation (Recommended for Strict Enforcement)
- If strong adversarial resistance is needed, create a **Standard (Non-Admin)** macOS user account for study sessions while keeping `macki` (`admin`) password-protected by the Guardian. Standard accounts cannot run `sudo`, modify `/Applications/StudyLock.app`, change system time, or bypass Screen Time.

## Layer 4 — Documented Limits on an Admin Account
- While logged into an Administrator account (`macki`), software cannot stop `sudo`, `kill -9`, `launchctl bootout`, deleting Application Support files, or macOS Recovery Mode.
- `PresentationOptions` apply only while StudyLock is foregrounded.
- `WKWebView` restrictions apply solely inside StudyLock's built-in browser.
- `FamilyControls`, `NEFilterDataProvider`, and `EndpointSecurity` are unavailable without paid Apple Developer Program enrollment and explicit Apple entitlement approval.
