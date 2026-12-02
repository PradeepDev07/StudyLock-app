#!/usr/bin/env bash
set -euo pipefail

# Verifies a Release StudyLock.app bundle, applies final signing/notarization/stapling,
# packages with ditto, validates extracted bundle contents, writes SHA-256 and metadata JSON.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

APP_PATH="${APP_PATH:-$REPO_ROOT/build/DerivedData/Build/Products/Release/StudyLock.app}"
ENTITLEMENTS_PATH="${ENTITLEMENTS_PATH:-$REPO_ROOT/StudyLock/Resources/StudyLock.entitlements}"
DIST_DIR="${DIST_DIR:-$REPO_ROOT/dist}"
ARCHIVE_BASENAME="${ARCHIVE_BASENAME:-StudyLock-arm64}"
METADATA_BASENAME="${METADATA_BASENAME:-release-metadata.json}"

EXPECTED_MARKETING_VERSION="${EXPECTED_MARKETING_VERSION:?EXPECTED_MARKETING_VERSION is required}"
EXPECTED_BUILD_NUMBER="${EXPECTED_BUILD_NUMBER:?EXPECTED_BUILD_NUMBER is required}"
RELEASE_TAG="${RELEASE_TAG:-v${EXPECTED_MARKETING_VERSION}}"
SIGNING_MODE="${SIGNING_MODE:-adhoc}" # adhoc | local_signed | developer_id
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
NOTARIZE_ENABLED="${NOTARIZE_ENABLED:-false}"
NOTARY_KEYCHAIN_PATH="${NOTARY_KEYCHAIN_PATH:-}"
NOTARY_KEYCHAIN_PROFILE="${NOTARY_KEYCHAIN_PROFILE:-}"

if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: Release app bundle not found at $APP_PATH" >&2
  exit 1
fi

EXECUTABLE_PATH="$APP_PATH/Contents/MacOS/StudyLock"
INFO_PLIST_PATH="$APP_PATH/Contents/Info.plist"

if [[ ! -x "$EXECUTABLE_PATH" || ! -f "$INFO_PLIST_PATH" ]]; then
  echo "Error: Invalid .app bundle structure at $APP_PATH" >&2
  exit 1
fi

# 1. Verify Apple Silicon ARM64 architecture
ARCHS_FOUND="$(lipo -archs "$EXECUTABLE_PATH")"
if [[ "$ARCHS_FOUND" != "arm64" ]]; then
  echo "Error: Expected single-architecture arm64 binary, found '$ARCHS_FOUND'" >&2
  exit 1
fi

# 2. Verify embedded Info.plist metadata matches single-source version
PLIST_BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO_PLIST_PATH")"
PLIST_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST_PATH")"
PLIST_BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO_PLIST_PATH")"
PLIST_MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$INFO_PLIST_PATH")"
PLIST_RELEASE_TAG="$(/usr/libexec/PlistBuddy -c 'Print :StudyLockReleaseTag' "$INFO_PLIST_PATH" 2>/dev/null || echo "")"

if [[ "$PLIST_BUNDLE_ID" != "com.studylock.app" ]]; then
  echo "Error: Unexpected CFBundleIdentifier '$PLIST_BUNDLE_ID'" >&2
  exit 1
fi
if [[ "$PLIST_SHORT_VERSION" != "$EXPECTED_MARKETING_VERSION" ]]; then
  echo "Error: Info.plist CFBundleShortVersionString '$PLIST_SHORT_VERSION' != expected '$EXPECTED_MARKETING_VERSION'" >&2
  exit 1
fi
if [[ "$PLIST_BUILD_VERSION" != "$EXPECTED_BUILD_NUMBER" ]]; then
  echo "Error: Info.plist CFBundleVersion '$PLIST_BUILD_VERSION' != expected '$EXPECTED_BUILD_NUMBER'" >&2
  exit 1
fi
if [[ "$PLIST_MIN_OS" != "15.0" ]]; then
  echo "Error: Unexpected LSMinimumSystemVersion '$PLIST_MIN_OS'" >&2
  exit 1
fi

# 3. Code sign according to selected mode
case "$SIGNING_MODE" in
  developer_id)
    if [[ -z "$SIGNING_IDENTITY" || "$SIGNING_IDENTITY" == "-" ]]; then
      echo "Error: SIGNING_IDENTITY must be a Developer ID Application certificate for developer_id mode" >&2
      exit 1
    fi
    KEYCHAIN_ARGS=()
    if [[ -n "$NOTARY_KEYCHAIN_PATH" ]]; then
      KEYCHAIN_ARGS=(--keychain "$NOTARY_KEYCHAIN_PATH")
    fi
    codesign --force --deep --options runtime --timestamp \
      "${KEYCHAIN_ARGS[@]}" \
      --entitlements "$ENTITLEMENTS_PATH" \
      --sign "$SIGNING_IDENTITY" \
      "$APP_PATH"
    HARDENED_RUNTIME="true"
    ;;
  local_signed)
    if [[ -z "$SIGNING_IDENTITY" || "$SIGNING_IDENTITY" == "-" ]]; then
      echo "Error: SIGNING_IDENTITY must specify a local certificate identity for local_signed mode" >&2
      exit 1
    fi
    codesign --force --deep \
      --entitlements "$ENTITLEMENTS_PATH" \
      --sign "$SIGNING_IDENTITY" \
      "$APP_PATH"
    HARDENED_RUNTIME="false"
    ;;
  adhoc)
    codesign --force --deep --sign - \
      --entitlements "$ENTITLEMENTS_PATH" \
      "$APP_PATH"
    HARDENED_RUNTIME="false"
    ;;
  *)
    echo "Error: Unsupported SIGNING_MODE '$SIGNING_MODE'" >&2
    exit 1
    ;;
esac

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
DESIGNATED_REQUIREMENT="$(codesign -d -r- "$APP_PATH" 2>&1 | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g')"

# 4. Package initial ZIP archive
mkdir -p "$DIST_DIR"
ZIP_PATH="$DIST_DIR/${ARCHIVE_BASENAME}.zip"
SHA_PATH="${ZIP_PATH}.sha256"
METADATA_PATH="$DIST_DIR/${METADATA_BASENAME}"

rm -f "$ZIP_PATH" "$SHA_PATH" "$METADATA_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

# 5. Conditional Apple Notarization + Stapling + Gatekeeper Verification
NOTARIZATION_STATUS="skipped_credentials_unavailable"
GATEKEEPER_STATUS="not_assessed_adhoc"

if [[ "$SIGNING_MODE" == "developer_id" ]]; then
  if [[ "$NOTARIZE_ENABLED" == "true" ]]; then
    if [[ -z "$NOTARY_KEYCHAIN_PROFILE" || -z "$NOTARY_KEYCHAIN_PATH" ]]; then
      echo "Error: NOTARY_KEYCHAIN_PATH and NOTARY_KEYCHAIN_PROFILE must be set when NOTARIZE_ENABLED=true" >&2
      exit 1
    fi
    xcrun notarytool submit "$ZIP_PATH" \
      --keychain "$NOTARY_KEYCHAIN_PATH" \
      --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" \
      --wait
    xcrun stapler staple "$APP_PATH"
    xcrun stapler validate "$APP_PATH"
    spctl --assess --type execute --verbose=2 --ignore-cache "$APP_PATH"

    # Re-package the stapled app bundle so distributed ZIP carries the offline ticket
    rm -f "$ZIP_PATH"
    ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"
    NOTARIZATION_STATUS="accepted_and_stapled"
    GATEKEEPER_STATUS="accepted_notarized_developer_id"
  else
    NOTARIZATION_STATUS="skipped_apple_id_credentials_missing"
    GATEKEEPER_STATUS="signed_developer_id_unnotarized"
  fi
elif [[ "$SIGNING_MODE" == "local_signed" ]]; then
  NOTARIZATION_STATUS="not_applicable_local_signed"
  GATEKEEPER_STATUS="local_certificate_only"
fi

# 6. Generate SHA-256 checksum
ZIP_BASENAME="$(basename "$ZIP_PATH")"
(
  cd "$DIST_DIR"
  shasum -a 256 "$ZIP_BASENAME" | tee "${ZIP_BASENAME}.sha256"
)
ZIP_SHA256="$(awk '{print $1}' "$SHA_PATH")"
ZIP_BYTES="$(wc -c < "$ZIP_PATH" | tr -d '[:space:]')"

# 7. Validate ZIP extraction integrity
VERIFY_TMP="$(mktemp -d)"
trap 'rm -rf "$VERIFY_TMP"' EXIT
ditto -x -k "$ZIP_PATH" "$VERIFY_TMP"
test -x "$VERIFY_TMP/StudyLock.app/Contents/MacOS/StudyLock"
test -f "$VERIFY_TMP/StudyLock.app/Contents/Info.plist"
test -f "$VERIFY_TMP/StudyLock.app/Contents/_CodeSignature/CodeResources"
codesign --verify --deep --strict "$VERIFY_TMP/StudyLock.app"

# 8. Emit structured release metadata JSON
COMMIT_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo "unknown")"
MACOS_OS_VERSION="$(sw_vers -productVersion)"
MACOS_BUILD_VERSION="$(sw_vers -buildVersion)"
XCODE_VERSION="$(xcodebuild -version | awk 'NR == 1 { print }')"
SWIFT_VERSION_LINE="$(swift --version | awk 'NR == 1 { print }')"

export PLIST_BUNDLE_ID RELEASE_TAG PLIST_SHORT_VERSION PLIST_BUILD_VERSION PLIST_RELEASE_TAG \
  PLIST_MIN_OS ARCHS_FOUND COMMIT_SHA SIGNING_MODE HARDENED_RUNTIME NOTARIZATION_STATUS \
  GATEKEEPER_STATUS DESIGNATED_REQUIREMENT ZIP_BASENAME ZIP_BYTES ZIP_SHA256 \
  MACOS_OS_VERSION MACOS_BUILD_VERSION XCODE_VERSION SWIFT_VERSION_LINE METADATA_PATH

python3 - <<'PY'
import json, os

metadata = {
    "bundleIdentifier": os.environ["PLIST_BUNDLE_ID"],
    "releaseTag": os.environ["RELEASE_TAG"],
    "marketingVersion": os.environ["PLIST_SHORT_VERSION"],
    "buildNumber": os.environ["PLIST_BUILD_VERSION"],
    "infoPlistReleaseTag": os.environ["PLIST_RELEASE_TAG"],
    "minimumSystemVersion": os.environ["PLIST_MIN_OS"],
    "architecture": os.environ["ARCHS_FOUND"],
    "commitSha": os.environ["COMMIT_SHA"],
    "signingMode": os.environ["SIGNING_MODE"],
    "hardenedRuntime": os.environ["HARDENED_RUNTIME"] == "true",
    "notarizationStatus": os.environ["NOTARIZATION_STATUS"],
    "gatekeeperStatus": os.environ["GATEKEEPER_STATUS"],
    "designatedRequirement": os.environ["DESIGNATED_REQUIREMENT"].strip(),
    "archiveFileName": os.environ["ZIP_BASENAME"],
    "archiveBytes": int(os.environ["ZIP_BYTES"]),
    "sha256": os.environ["ZIP_SHA256"],
    "buildEnvironment": {
        "macOSVersion": os.environ["MACOS_OS_VERSION"],
        "macOSBuild": os.environ["MACOS_BUILD_VERSION"],
        "xcode": os.environ["XCODE_VERSION"],
        "swift": os.environ["SWIFT_VERSION_LINE"],
    },
}

with open(os.environ["METADATA_PATH"], "w", encoding="utf-8") as fh:
    json.dump(metadata, fh, indent=2)
    fh.write("\n")
PY

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "zip_path=$ZIP_PATH"
    echo "sha_path=$SHA_PATH"
    echo "metadata_path=$METADATA_PATH"
    echo "zip_sha256=$ZIP_SHA256"
    echo "zip_bytes=$ZIP_BYTES"
    echo "notarization_status=$NOTARIZATION_STATUS"
    echo "gatekeeper_status=$GATEKEEPER_STATUS"
  } >> "$GITHUB_OUTPUT"
fi

echo "Packaged & verified: $ZIP_PATH ($ZIP_BYTES bytes, SHA-256: $ZIP_SHA256)"
