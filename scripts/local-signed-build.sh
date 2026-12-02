#!/usr/bin/env bash
set -euo pipefail

# Helper script for macOS developers to build, locally sign, verify, and optionally install
# StudyLock without committing certificates or secrets to Git.
# Usage:
#   ./scripts/local-signed-build.sh
#   ./scripts/local-signed-build.sh --identity "StudyLock Local Signing" --install

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

LOCAL_IDENTITY="-"
INSTALL_TO_APPS="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity)
      LOCAL_IDENTITY="${2:?Missing certificate identity after --identity}"
      shift 2
      ;;
    --install)
      INSTALL_TO_APPS="true"
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--identity \"Cert Name\"] [--install]" >&2
      exit 1
      ;;
  esac
done

eval "$("$SCRIPT_DIR/resolve-version.sh")"

cd "$REPO_ROOT"
xcodegen generate

xcodebuild test \
  -project StudyLock.xcodeproj \
  -scheme StudyLock \
  -destination 'platform=macOS,arch=arm64' \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  MARKETING_VERSION="$MARKETING_VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  STUDYLOCK_RELEASE_TAG="$RELEASE_TAG"

SIGN_MODE="adhoc"
if [[ "$LOCAL_IDENTITY" != "-" ]]; then
  SIGN_MODE="local_signed"
fi

xcodebuild build \
  -project StudyLock.xcodeproj \
  -scheme StudyLock \
  -configuration Release \
  -derivedDataPath build/DerivedData \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  MARKETING_VERSION="$MARKETING_VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  STUDYLOCK_RELEASE_TAG="$RELEASE_TAG"

EXPECTED_MARKETING_VERSION="$MARKETING_VERSION" \
EXPECTED_BUILD_NUMBER="$BUILD_NUMBER" \
RELEASE_TAG="$RELEASE_TAG" \
SIGNING_MODE="$SIGN_MODE" \
SIGNING_IDENTITY="$LOCAL_IDENTITY" \
ARCHIVE_BASENAME="StudyLock-${RELEASE_TAG}-arm64" \
"$SCRIPT_DIR/verify-and-package-release.sh"

if [[ "$INSTALL_TO_APPS" == "true" ]]; then
  APP_SRC="$REPO_ROOT/build/DerivedData/Build/Products/Release/StudyLock.app"
  echo "Installing StudyLock.app into /Applications/StudyLock.app (existing user data in ~/Library/Application Support/StudyLock/ is untouched)..."
  ditto "$APP_SRC" "/Applications/StudyLock.app"
  codesign --verify --deep --strict --verbose=2 "/Applications/StudyLock.app"
  echo "Installed /Applications/StudyLock.app"
fi
