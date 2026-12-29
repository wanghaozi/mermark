#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
OUTPUT_DIR="${PROJECT_DIR}/build"
APP_DIR="${OUTPUT_DIR}/Mermark.app"
ARM_APP_DIR="${OUTPUT_DIR}/Mermark-arm64.app"
INTEL_APP_DIR="${OUTPUT_DIR}/Mermark-x86_64.app"
UNIVERSAL_APP_DIR="${OUTPUT_DIR}/Mermark-universal.app"

cd "${PROJECT_DIR}"

APP_VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "${PROJECT_DIR}/App/Info.plist")"
if [[ -n "${MERMARK_EXPECT_VERSION:-}" && "${APP_VERSION}" != "${MERMARK_EXPECT_VERSION}" ]]; then
  echo "Version mismatch: Info.plist has ${APP_VERSION}, expected ${MERMARK_EXPECT_VERSION}" >&2
  exit 1
fi
MODULE_CACHE_DIR="${PROJECT_DIR}/.build/module-cache"
ARM_BUILD_DIR="${PROJECT_DIR}/.build/arm64"
INTEL_BUILD_DIR="${PROJECT_DIR}/.build/x86_64"
mkdir -p "${MODULE_CACHE_DIR}"

# Some standalone Command Line Tools releases expose a newer compiler next to
# a mismatched current SDK. The 15.4 SDK is ABI-compatible with our macOS 13
# deployment target and provides a stable fallback. Full Xcode installations
# use their selected SDK normally.
if [[ -n "${SDKROOT:-}" ]]; then
  SDK_PATH="${SDKROOT}"
elif [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk" ]] && [[ "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" ]]; then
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

echo "Building Mermark (release, arm64)…"
"${SWIFT_ENV[@]}" swift build \
  -c release \
  --product Mermark \
  --disable-sandbox \
  --triple arm64-apple-macosx13.0 \
  --build-path "${ARM_BUILD_DIR}"

echo "Building Mermark (release, x86_64)…"
"${SWIFT_ENV[@]}" swift build \
  -c release \
  --product Mermark \
  --disable-sandbox \
  --triple x86_64-apple-macosx13.0 \
  --build-path "${INTEL_BUILD_DIR}"

ARM_BIN_DIR="$("${SWIFT_ENV[@]}" swift build -c release --show-bin-path --disable-sandbox --triple arm64-apple-macosx13.0 --build-path "${ARM_BUILD_DIR}")"
INTEL_BIN_DIR="$("${SWIFT_ENV[@]}" swift build -c release --show-bin-path --disable-sandbox --triple x86_64-apple-macosx13.0 --build-path "${INTEL_BUILD_DIR}")"

if [[ ! -x "${ARM_BIN_DIR}/Mermark" || ! -x "${INTEL_BIN_DIR}/Mermark" ]]; then
  echo "Build succeeded but an architecture-specific Mermark executable was not found." >&2
  exit 1
fi

UNIVERSAL_BINARY="${PROJECT_DIR}/.build/Mermark-universal"
lipo -create \
  "${ARM_BIN_DIR}/Mermark" \
  "${INTEL_BIN_DIR}/Mermark" \
  -output "${UNIVERSAL_BINARY}"

RESOURCE_BUNDLE="${ARM_BIN_DIR}/Mermark_Mermark.bundle"
if [[ ! -d "${RESOURCE_BUNDLE}" ]]; then
  echo "Missing SwiftPM resource bundle at ${RESOURCE_BUNDLE}" >&2
  exit 1
fi

build_app() {
  local output_app="$1"
  local executable="$2"

  rm -rf "${output_app}"
  mkdir -p "${output_app}/Contents/MacOS" "${output_app}/Contents/Resources"

  cp "${executable}" "${output_app}/Contents/MacOS/Mermark"
  cp "${PROJECT_DIR}/App/Info.plist" "${output_app}/Contents/Info.plist"
  if [[ -f "${PROJECT_DIR}/App/AppIcon.icns" ]]; then
    cp "${PROJECT_DIR}/App/AppIcon.icns" "${output_app}/Contents/Resources/AppIcon.icns"
  fi
  cp -R "${RESOURCE_BUNDLE}" "${output_app}/Contents/Resources/Mermark_Mermark.bundle"
  chmod +x "${output_app}/Contents/MacOS/Mermark"

  if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "${output_app}" >/dev/null
  fi
}

build_app "${ARM_APP_DIR}" "${ARM_BIN_DIR}/Mermark"
build_app "${INTEL_APP_DIR}" "${INTEL_BIN_DIR}/Mermark"
build_app "${APP_DIR}" "${UNIVERSAL_BINARY}"

rm -rf "${UNIVERSAL_APP_DIR}"
cp -R "${APP_DIR}" "${UNIVERSAL_APP_DIR}"

ARM_ZIP="${OUTPUT_DIR}/Mermark-${APP_VERSION}-macos-arm64.zip"
INTEL_ZIP="${OUTPUT_DIR}/Mermark-${APP_VERSION}-macos-x86_64.zip"
UNIVERSAL_ZIP="${OUTPUT_DIR}/Mermark-${APP_VERSION}-macos-universal.zip"
rm -f "${ARM_ZIP}" "${INTEL_ZIP}" "${UNIVERSAL_ZIP}"
ditto -c -k --sequesterRsrc --keepParent "${ARM_APP_DIR}" "${ARM_ZIP}"
ditto -c -k --sequesterRsrc --keepParent "${INTEL_APP_DIR}" "${INTEL_ZIP}"
ditto -c -k --sequesterRsrc --keepParent "${UNIVERSAL_APP_DIR}" "${UNIVERSAL_ZIP}"

SHA_FILE="${OUTPUT_DIR}/SHA256SUMS.txt"
(
  cd "${OUTPUT_DIR}"
  shasum -a 256 \
    "$(basename "${ARM_ZIP}")" \
    "$(basename "${INTEL_ZIP}")" \
    "$(basename "${UNIVERSAL_ZIP}")" \
    > "${SHA_FILE}"
)

echo "Created ${ARM_APP_DIR}"
echo "Created ${INTEL_APP_DIR}"
echo "Created ${UNIVERSAL_APP_DIR}"
echo "Created ${ARM_ZIP}"
echo "Created ${INTEL_ZIP}"
echo "Created ${UNIVERSAL_ZIP}"
echo "Created ${SHA_FILE}"
