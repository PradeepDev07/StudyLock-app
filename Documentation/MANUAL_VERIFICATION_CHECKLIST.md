# StudyLock — Manual macOS Verification Checklist

**Target Device:** Apple Silicon Mac (`MacBookAir10,1`, macOS 15.0+ / 26.6.2)  
**Artifact Source:** `StudyLock-arm64.zip` from GitHub Actions `StudyLock macOS CI`

> [!IMPORTANT]
> Automated CI verifies compilation, Swift 6 strict concurrency, unit tests (domain logic, mock workspace/provider failure injection, real `WKWebView` instantiation, real `/System/Applications` bundle scanning, and real `NSWorkspace.runningApplications` safe-list inspection), Release `arm64` build, and ad-hoc `codesign --verify --strict`.
> Physical GUI rendering, `NSOpenPanel`, live external app termination, `PresentationOptions` foreground focus, and hardware sleep/wake **must** be manually verified using this checklist.

---

## 1. Installation & Launch
- [ ] Download `StudyLock-arm64.zip` and verify SHA-256 against `StudyLock-arm64.zip.sha256`.
- [ ] Unzip and move `StudyLock.app` to `/Applications/StudyLock.app`.
- [ ] Clear Gatekeeper quarantine or approve via **System Settings > Privacy & Security > Open Anyway** (`xattr -cr /Applications/StudyLock.app`).
- [ ] Launch `StudyLock.app` and verify onboarding completes and starter environments (`Programming Study`, `Mathematics Study`, `Browser-Focused Reading`) appear.

## 2. Study Environment Configuration (Phase 3A–3C)
- [ ] Open **Environments** and create a new environment.
- [ ] Rename, edit, and duplicate an environment; verify duplicate names are rejected cleanly.
- [ ] Set a different environment as default; verify default persistence after quitting and relaunching StudyLock.
- [ ] Attempt to delete the last remaining environment and confirm deletion is prevented; delete a secondary environment with confirmation dialog.
- [ ] Open **Choose Installed...** and verify installed macOS applications load with real icons and bundle identifiers.
- [ ] Open **Browse...** (`NSOpenPanel`) and add a `.app` bundle; verify duplicate app additions are prevented.
- [ ] Temporarily move or rename a test app bundle and confirm StudyLock flags it as relocated or unavailable.
- [ ] Add websites (`developer.apple.com`, `HTTPS://GitHub.com:443/apple`, `bücher.example`) and verify normalization, subdomain policy switching (`Exact host`, `Exact + www`, `*.subdomains`), and rejection of invalid domains / IP addresses (`127.0.0.1`) / `javascript:` schemes.

## 3. Controlled Study Browser (`WKWebView`, Phase 3D)
- [ ] Open **Study Browser** and load a permitted website (e.g. `https://github.com`).
- [ ] Verify Back, Forward, Reload, Stop, and loading progress bar work smoothly.
- [ ] Attempt to navigate to a disallowed domain (e.g. `https://youtube.com`), lookalike (`https://evilgithub.com`), IP URL (`http://127.0.0.1`), and `javascript:alert(1)`; verify the Blocked Navigation screen appears without crashing and **Return to Study** works.
- [ ] Click a `target="_blank"` link on an allowed page and confirm it does not spawn an uncontrolled external popup window.

## 4. Authorization, Policies & Restriction Activation (Phase 4)
- [ ] Open **Settings & Capabilities** and verify the macOS Restriction Capabilities matrix truthfully reports:
  - `StudyLock Browser Website Allowlist`: `Supported`
  - `Unsandboxed App Guard (NSWorkspace)`: `Authorization Required` (before consent) or `Supported` (after consent)
  - `System-Wide Screen Time App Shielding`: `Unsupported`
  - `System-Wide External Website Filtering`: `Requires Entitlement`
- [ ] Attempt to start a session with **Balanced Study** before authorizing App Guard; verify authorization prompt appears and **Deny** cleanly blocks App Guard start while offering **Start Unrestricted Session** or **Browser-Focused Study**.
- [ ] Authorize App Guard, start a **Balanced Study** or **Strict Study** session, and verify:
  - Editing the source environment afterward does **not** alter the active session's snapshot rules.
  - Opening an unapproved external browser (e.g. Safari, Chrome, or Comet) triggers `NSWorkspace` App Guard termination/hiding and logs an entry under **Recent App Guard Actions**.
  - `Finder`, `Dock`, and `StudyLock` remain undisturbed.
  - In **Strict Study**, Dock and `Cmd+Tab` are hidden/disabled while StudyLock is foregrounded, and restored immediately when switching to an allowed app or ending the session.

## 5. Session Completion, Cancellation, Crash Recovery & Sleep/Wake
- [ ] Start a 10s or 30s **Dev Test** session and let it expire normally; verify restrictions deactivate and environment restores automatically regardless of which tab is selected.
- [ ] Start another session and click **Cancel Session** -> confirm cancellation; verify restrictions deactivate immediately and the session appears as `Cancelled by User` in **History**.
- [ ] Start a session, force-quit StudyLock (`kill -9 <pid>` or Activity Monitor), relaunch StudyLock, and verify the active session and supported restrictions recover accurately (or complete & clean up if the timer expired while closed).
- [ ] Start a session, close the MacBook Air lid (sleep) for 60+ seconds, wake the laptop, and verify remaining countdown time reflects real elapsed continuous uptime.
- [ ] Revoke App Guard permission in **Settings** while a session is active and verify App Guard deactivates immediately without crashing.
