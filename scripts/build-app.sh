#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
OUTPUT_DIR="${PROJECT_DIR}/build"
APP_DIR="${OUTPUT_DIR}/Mermark.app"

cd "${PROJECT_DIR}"

MODULE_CACHE_DIR="${PROJECT_DIR}/.build/module-cache"
mkdir -p "${MODULE_CACHE_DIR}"

# Some standalone Command Line Tools releases expose a newer compiler next to
# a mismatched current SDK. The 15.4 SDK is ABI-compatible with our macOS 13
# deployment target and provides a stable fallback. Full Xcode installations
# use their selected SDK normally.
if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk" ]] && [[ "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" ]]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk"
else
  SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
fi

SWIFT_ENV=(
  /usr/bin/env
  "SDKROOT=${SDK_PATH}"
  "CLANG_MODULE_CACHE_PATH=${MODULE_CACHE_DIR}"
  "SWIFTPM_MODULECACHE_OVERRIDE=${MODULE_CACHE_DIR}"
)

echo "Building Mermark (release)…"
"${SWIFT_ENV[@]}" swift build -c release --product Mermark --disable-sandbox
BIN_DIR="$("${SWIFT_ENV[@]}" swift build -c release --show-bin-path --disable-sandbox)"

if [[ ! -x "${BIN_DIR}/Mermark" ]]; then
  echo "Build succeeded but the Mermark executable was not found." >&2
  exit 1
fi

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

cp "${BIN_DIR}/Mermark" "${APP_DIR}/Contents/MacOS/Mermark"
cp "${PROJECT_DIR}/App/Info.plist" "${APP_DIR}/Contents/Info.plist"
if [[ -f "${PROJECT_DIR}/App/AppIcon.icns" ]]; then
  cp "${PROJECT_DIR}/App/AppIcon.icns" "${APP_DIR}/Contents/Resources/AppIcon.icns"
fi

RESOURCE_BUNDLE="${BIN_DIR}/Mermark_Mermark.bundle"
if [[ ! -d "${RESOURCE_BUNDLE}" ]]; then
  echo "Missing SwiftPM resource bundle at ${RESOURCE_BUNDLE}" >&2
  exit 1
fi

cp -R "${RESOURCE_BUNDLE}" "${APP_DIR}/Contents/Resources/Mermark_Mermark.bundle"

chmod +x "${APP_DIR}/Contents/MacOS/Mermark"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "${APP_DIR}" >/dev/null
fi

echo "Created ${APP_DIR}"
