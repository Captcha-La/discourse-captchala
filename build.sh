#!/usr/bin/env bash
# discourse-captchala — release packager.
#
# Discourse plugins ship as a top-level folder named after the plugin
# (Discourse looks for `plugins/<plugin-name>/plugin.rb`). The GitHub
# distribution model is "git clone the repo into <discourse>/plugins/", so
# we need to package as `discourse-captchala/` containing the plugin tree
# at its root — NOT `discourse/discourse-captchala/...`.
#
# Output: ./release/discourse-captchala-<version>.zip

set -euo pipefail

PLUGIN_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RELEASE_DIR="${PLUGIN_DIR}/release"
STAGING_DIR="${PLUGIN_DIR}/release/staging"

# Read version from the canonical monorepo VERSION file if present, else
# fall back to the value embedded in plugin.rb.
VERSION_FILE="${PLUGIN_DIR}/../VERSION"
if [[ -f "${VERSION_FILE}" ]]; then
  VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"
else
  VERSION="$(grep -E '^# version:' "${PLUGIN_DIR}/plugin.rb" | head -n1 | awk '{print $3}')"
fi

if [[ -z "${VERSION}" ]]; then
  echo "[build.sh] could not determine version" >&2
  exit 1
fi

mkdir -p "${RELEASE_DIR}"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}/discourse-captchala"

# Copy plugin tree into staging/discourse-captchala/. We exclude the
# release/ and spec/ directories from the published zip — release/ is
# build output, spec/ is for our CI only (Discourse's plugin spec runner
# reads spec/ from the live tree, not from a release zip).
( cd "${PLUGIN_DIR}" && tar cf - \
    --exclude='./release' --exclude='./build.sh' --exclude='./SUBMIT.md' \
    --exclude='./.git' --exclude='./.github' . ) \
  | ( cd "${STAGING_DIR}/discourse-captchala" && tar xf - )

ZIP_NAME="discourse-captchala-${VERSION}.zip"
( cd "${STAGING_DIR}" && zip -r "${RELEASE_DIR}/${ZIP_NAME}" "discourse-captchala/" >/dev/null )

rm -rf "${STAGING_DIR}"

echo "[build.sh] wrote ${RELEASE_DIR}/${ZIP_NAME}"
