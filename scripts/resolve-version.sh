#!/usr/bin/env bash
set -euo pipefail

# Resolves single-source version metadata from a Git tag (e.g., v1.0.0-beta.1)
# or falls back to the repository VERSION file for non-tag builds.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

RAW_TAG="${TAG_NAME:-}"
if [[ -z "$RAW_TAG" && "${GITHUB_REF_TYPE:-}" == "tag" ]]; then
  RAW_TAG="${GITHUB_REF_NAME:-}"
fi

IS_TAG_RELEASE="false"
PRERELEASE_CHANNEL=""
IS_PRERELEASE="false"

if [[ -n "$RAW_TAG" ]]; then
  if [[ ! "$RAW_TAG" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)(-([A-Za-z0-9.-]+))?$ ]]; then
    echo "::error::Invalid release tag '$RAW_TAG'. Expected format: vMAJOR.MINOR.PATCH or vMAJOR.MINOR.PATCH-prerelease" >&2
    exit 1
  fi
  RELEASE_TAG="$RAW_TAG"
  MARKETING_VERSION="${BASH_REMATCH[1]}"
  PRERELEASE_CHANNEL="${BASH_REMATCH[3]:-}"
  IS_TAG_RELEASE="true"
  if [[ -n "$PRERELEASE_CHANNEL" ]]; then
    IS_PRERELEASE="true"
  fi
else
  BASE_VERSION_FILE="$REPO_ROOT/VERSION"
  if [[ ! -f "$BASE_VERSION_FILE" ]]; then
    echo "::error::Missing VERSION file at $BASE_VERSION_FILE" >&2
    exit 1
  fi
  BASE_VERSION="$(tr -d '[:space:]' < "$BASE_VERSION_FILE")"
  if [[ ! "$BASE_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "::error::Invalid base VERSION '$BASE_VERSION'. Expected MAJOR.MINOR.PATCH" >&2
    exit 1
  fi
  MARKETING_VERSION="$BASE_VERSION"
  SHORT_SHA="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo "local")"
  RELEASE_TAG="v${MARKETING_VERSION}-ci.${SHORT_SHA}"
fi

if [[ -n "${BUILD_NUMBER_OVERRIDE:-}" ]]; then
  BUILD_NUMBER="$BUILD_NUMBER_OVERRIDE"
elif [[ -n "${GITHUB_RUN_NUMBER:-}" ]]; then
  BUILD_NUMBER="$GITHUB_RUN_NUMBER"
else
  BUILD_NUMBER="$(git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || echo "1")"
fi

if [[ ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "::error::Invalid numeric build number '$BUILD_NUMBER'" >&2
  exit 1
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "release_tag=$RELEASE_TAG"
    echo "marketing_version=$MARKETING_VERSION"
    echo "prerelease_channel=$PRERELEASE_CHANNEL"
    echo "is_prerelease=$IS_PRERELEASE"
    echo "is_tag_release=$IS_TAG_RELEASE"
    echo "build_number=$BUILD_NUMBER"
  } >> "$GITHUB_OUTPUT"
fi

echo "RELEASE_TAG=$RELEASE_TAG"
echo "MARKETING_VERSION=$MARKETING_VERSION"
echo "PRERELEASE_CHANNEL=$PRERELEASE_CHANNEL"
echo "IS_PRERELEASE=$IS_PRERELEASE"
echo "IS_TAG_RELEASE=$IS_TAG_RELEASE"
echo "BUILD_NUMBER=$BUILD_NUMBER"
