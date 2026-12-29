#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="AudioLane"
BUILD_CONFIG="${BUILD_CONFIG:-release}"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
BUILD_DIR="${ROOT_DIR}/.build"

cd "${ROOT_DIR}"

echo "[build] Building ${APP_NAME} (${BUILD_CONFIG})..."
if [[ "${USE_SWIFTC:-0}" == "1" ]]; then
  mkdir -p "${BUILD_DIR}/${BUILD_CONFIG}"
  BINARY_PATH="${BUILD_DIR}/${BUILD_CONFIG}/${APP_NAME}"
  OPT_FLAG="-O"
  [[ "${BUILD_CONFIG}" == "debug" ]] && OPT_FLAG="-Onone"
  swiftc \
    -target arm64-apple-macosx14.0 \
    "${OPT_FLAG}" \
    -swift-version 5 \
    -parse-as-library \
    -module-name "${APP_NAME}" \
    -framework AppKit \
    -framework SwiftUI \
    -framework CoreAudio \
    -framework AudioToolbox \
    -framework ServiceManagement \
    -o "${BINARY_PATH}" \
    Sources/AudioLane/*.swift
else
  swift build -c "${BUILD_CONFIG}" --disable-sandbox --scratch-path "${BUILD_DIR}"
  BINARY_PATH="$(swift build -c "${BUILD_CONFIG}" --disable-sandbox --scratch-path "${BUILD_DIR}" --show-bin-path)/${APP_NAME}"
fi

if [[ ! -f "${BINARY_PATH}" ]]; then
  echo "[error] Built binary not found at ${BINARY_PATH}" >&2
  exit 1
fi

echo "[build] Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BINARY_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}"/Resources/Icons/*.icns "${RESOURCES_DIR}/"
cp "${ROOT_DIR}/Info.plist" "${CONTENTS_DIR}/Info.plist"
printf 'APPL????' > "${CONTENTS_DIR}/PkgInfo"

if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  echo "[sign] Signing with identity: ${CODESIGN_IDENTITY}"
  codesign \
    --force \
    --options runtime \
    --timestamp \
    --entitlements "${ROOT_DIR}/AudioLane.entitlements" \
    --sign "${CODESIGN_IDENTITY}" \
    "${APP_BUNDLE}"
else
  echo "[sign] No CODESIGN_IDENTITY set; applying ad-hoc signature for local testing..."
  codesign \
    --force \
    --entitlements "${ROOT_DIR}/AudioLane.entitlements" \
    --sign - \
    "${APP_BUNDLE}"
fi

echo "[verify] Checking signature..."
codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"

echo "[done] Built bundle at: ${APP_BUNDLE}"
