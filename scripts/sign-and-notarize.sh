#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/dist/AudioLane.app"
ZIP_PATH="${ROOT_DIR}/dist/AudioLane-notary.zip"

if [[ -z "${CODESIGN_IDENTITY:-}" ]]; then
  echo "[error] Set CODESIGN_IDENTITY (e.g. 'Developer ID Application: Your Name (TEAMID)')." >&2
  exit 1
fi

echo "[1/4] Building & Developer ID signing AudioLane.app..."
CODESIGN_IDENTITY="${CODESIGN_IDENTITY}" "${ROOT_DIR}/scripts/build-app.sh"

echo "[2/4] Verifying hardened runtime & entitlements..."
codesign -dv --entitlements - "${APP_BUNDLE}"

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "[info] NOTARY_PROFILE not set; skipping notarization."
  echo "[info] Use xcrun notarytool store-credentials interactively and export NOTARY_PROFILE."
  exit 0
fi

echo "[3/4] Archiving & submitting for notarization via profile '${NOTARY_PROFILE}'..."
rm -f "${ZIP_PATH}"
ditto -c -k --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"
xcrun notarytool submit "${ZIP_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait

echo "[4/4] Stapling ticket & verifying Gatekeeper..."
xcrun stapler staple "${APP_BUNDLE}"
spctl --assess --type execute --verbose=4 "${APP_BUNDLE}"

echo "[done] Signed, notarized, and stapled: ${APP_BUNDLE}"
