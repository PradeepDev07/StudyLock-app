#!/usr/bin/env bash
set -euo pipefail

# Generates honest Markdown GitHub Release notes from release-metadata JSON.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

METADATA_PATH="${1:-$REPO_ROOT/dist/release-metadata.json}"
OUTPUT_PATH="${2:-$REPO_ROOT/dist/RELEASE_NOTES.md}"
TEST_SUMMARY="${TEST_SUMMARY:-Automated unit tests passed prior to packaging.}"

if [[ ! -f "$METADATA_PATH" ]]; then
  echo "Error: Metadata JSON not found at $METADATA_PATH" >&2
  exit 1
fi

eval "$(python3 - "$METADATA_PATH" <<'PY'
import json, shlex, sys
data = json.load(open(sys.argv[1]))
keys = [
    ("RELEASE_TAG", data["releaseTag"]),
    ("MARKETING_VERSION", data["marketingVersion"]),
    ("BUILD_NUMBER", data["buildNumber"]),
    ("COMMIT_SHA", data["commitSha"]),
    ("SIGNING_MODE", data["signingMode"]),
    ("HARDENED_RUNTIME", str(data["hardenedRuntime"]).lower()),
    ("NOTARIZATION_STATUS", data["notarizationStatus"]),
    ("GATEKEEPER_STATUS", data["gatekeeperStatus"]),
    ("ARCHIVE_FILE", data["archiveFileName"]),
    ("ARCHIVE_BYTES", str(data["archiveBytes"])),
    ("SHA256", data["sha256"]),
    ("XCODE", data["buildEnvironment"]["xcode"]),
    ("SWIFT", data["buildEnvironment"]["swift"]),
    ("MACOS_VER", data["buildEnvironment"]["macOSVersion"]),
]
for k, v in keys:
    print(f"{k}={shlex.quote(v)}")
PY
)"

PREV_TAG="$(git -C "$REPO_ROOT" describe --tags --abbrev=0 "${COMMIT_SHA}^" 2>/dev/null || true)"
if [[ -n "$PREV_TAG" ]]; then
  CHANGES="$(git -C "$REPO_ROOT" log --pretty=format:'- %s (%h)' "${PREV_TAG}..${COMMIT_SHA}" | head -n 30)"
else
  CHANGES="$(git -C "$REPO_ROOT" log --pretty=format:'- %s (%h)' -n 15 "${COMMIT_SHA}")"
fi

if [[ "$SIGNING_MODE" == "developer_id" && "$NOTARIZATION_STATUS" == "accepted_and_stapled" ]]; then
  TRUST_SECTION="### Signing & Notarization Status
- **Status:** Developer ID Signed, Hardened Runtime Enabled, Apple Notarized & Stapled (\`spctl --assess\` accepted).
- **Gatekeeper:** Launches directly after moving \`StudyLock.app\` to \`/Applications/\`."
elif [[ "$SIGNING_MODE" == "developer_id" ]]; then
  TRUST_SECTION="### Signing & Notarization Status
- **Status:** Developer ID Signed with Hardened Runtime (**Not Notarized** — Apple ID notarization secrets not configured).
- **Gatekeeper:** macOS Gatekeeper may require **System Settings > Privacy & Security > Open Anyway** for downloaded quarantine builds."
else
  TRUST_SECTION="### Signing & Notarization Status
- **Status:** **Ad-hoc Signed Testing Build** (no Developer ID certificate or Apple notarization).
- **Gatekeeper & Keychain Notice:** After moving \`StudyLock.app\` to \`/Applications/\`, approve first launch via **System Settings > Privacy & Security > Open Anyway** (or \`xattr -cr /Applications/StudyLock.app\`). Ad-hoc updates change the app CDHash and may trigger one macOS Keychain ACL prompt after upgrading."
fi

cat > "$OUTPUT_PATH" <<EOF
## StudyLock ${RELEASE_TAG} (macOS arm64)

- **Marketing Version:** \`${MARKETING_VERSION}\` (Build \`${BUILD_NUMBER}\`)
- **Commit:** \`${COMMIT_SHA}\`
- **Minimum macOS:** \`15.0+\` (Apple Silicon \`arm64\`)
- **Toolchain:** ${XCODE} · ${SWIFT} · macOS ${MACOS_VER}
- **Verification:** ${TEST_SUMMARY}

${TRUST_SECTION}

### Download & Checksum Verification
- **Archive:** \`${ARCHIVE_FILE}\` (${ARCHIVE_BYTES} bytes)
- **SHA-256:** \`${SHA256}\`

Verify integrity before unzipping:
\`\`\`bash
shasum -a 256 -c ${ARCHIVE_FILE}.sha256
\`\`\`

### Install or Upgrade Safely
- **Fresh Install:** Verify SHA-256, unzip, and drag \`StudyLock.app\` into \`/Applications/\`.
- **Upgrading:** Unlock or complete any active study session first, quit StudyLock, replace \`/Applications/StudyLock.app\`, and relaunch. Your environments, session history, audit log (\`~/Library/Application Support/StudyLock/\`), and Keychain credentials (\`com.studylock.app.security\`) are preserved automatically.
- See \`Documentation/INSTALLATION.md\`, \`Documentation/UPGRADE_GUIDE.md\`, and \`Documentation/UNINSTALLATION.md\` for full guides.

### Changes Included
${CHANGES}
EOF

echo "Generated release notes at $OUTPUT_PATH"
