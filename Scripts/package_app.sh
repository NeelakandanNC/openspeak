#!/usr/bin/env bash
# package_app.sh — wrap the SwiftPM-built binary into Sat.app.
#
# Expects Scripts/bootstrap.sh to have already populated:
#   Resources/python/   — embedded Python interpreter + site-packages
#   Resources/models/   — MOSS-Audio weights
#   Resources/sidecar/  — moss_sidecar.py + rpc.py
#
# Produces dist/Sat.app, ad-hoc signed (sufficient for local launch).

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="${PROJECT_DIR}/dist"
APP="${DIST}/Sat.app"
CONTENTS="${APP}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"
CONFIG="${1:-release}"

log() { printf '\033[1;36m[package]\033[0m %s\n' "$*"; }

log "building Swift binary (${CONFIG})"
( cd "${PROJECT_DIR}" && swift build -c "${CONFIG}" --arch arm64 )
BIN="${PROJECT_DIR}/.build/arm64-apple-macosx/${CONFIG}/Sat"
test -x "${BIN}" || { echo "binary not found at ${BIN}" >&2; exit 1; }

log "assembling ${APP}"
rm -rf "${APP}"
mkdir -p "${MACOS}" "${RESOURCES}"

cp "${BIN}" "${MACOS}/Sat"
cp "${PROJECT_DIR}/Resources/Info.plist" "${CONTENTS}/Info.plist"

# Embed sidecar + interpreter + weights. These paths must mirror what
# AppEnvironment.swift expects under Bundle.main.resourceURL.
cp -R "${PROJECT_DIR}/Resources/sidecar" "${RESOURCES}/sidecar"
if [[ -d "${PROJECT_DIR}/Resources/python" ]]; then
    cp -R "${PROJECT_DIR}/Resources/python" "${RESOURCES}/python"
fi
if [[ -d "${PROJECT_DIR}/Resources/models" ]]; then
    cp -R "${PROJECT_DIR}/Resources/models" "${RESOURCES}/models"
fi

log "ad-hoc signing"
codesign --force --deep --sign - \
    --entitlements "${PROJECT_DIR}/Resources/Sat.entitlements" \
    --options runtime \
    "${APP}" || {
        # Fallback without hardened runtime if codesign rejects the embedded
        # Python — common on first run before paths are fixed up.
        codesign --force --deep --sign - "${APP}"
    }

log "built ${APP}"
log "launch with: open '${APP}'"
