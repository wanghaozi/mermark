#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
MODULE_CACHE_DIR="${PROJECT_DIR}/.build/module-cache"
CHECK_BINARY="${PROJECT_DIR}/.build/outline-parser-check"
HIGHLIGHT_CHECK_BINARY="${PROJECT_DIR}/.build/syntax-highlighter-check"
LAYOUT_CHECK_BINARY="${PROJECT_DIR}/.build/layout-store-check"

cd "${PROJECT_DIR}"
mkdir -p "${MODULE_CACHE_DIR}"

if [[ -n "${SDKROOT:-}" ]]; then
  SDK_PATH="${SDKROOT}"
elif [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk" ]] && [[ "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" ]]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk"
else
  SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
fi

echo "Checking JavaScript and app metadata…"
node --check Sources/Mermark/Resources/preview.js
node --check Sources/Mermark/Resources/diagrams.js
plutil -lint App/Info.plist

echo "Checking Markdown outline parser…"
/usr/bin/env \
  "SDKROOT=${SDK_PATH}" \
  "CLANG_MODULE_CACHE_PATH=${MODULE_CACHE_DIR}" \
  swiftc \
  Sources/Mermark/Model/EditorModels.swift \
  Tests/OutlineParserCheck/main.swift \
  -o "${CHECK_BINARY}"
"${CHECK_BINARY}"

echo "Checking Markdown syntax highlighting…"
/usr/bin/env \
  "SDKROOT=${SDK_PATH}" \
  "CLANG_MODULE_CACHE_PATH=${MODULE_CACHE_DIR}" \
  swiftc \
  -parse-as-library \
  Sources/Mermark/Model/AppTheme.swift \
  Sources/Mermark/Editor/HighlightScanner.swift \
  Sources/Mermark/Editor/MarkdownSyntaxHighlighter.swift \
  Tests/SyntaxHighlighterCheck/main.swift \
  -o "${HIGHLIGHT_CHECK_BINARY}"
"${HIGHLIGHT_CHECK_BINARY}"

echo "Checking LineIndexCheck…"
env SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH="$MODULE_CACHE_DIR" \
  swiftc -swift-version 6 -parse-as-library \
  Sources/Mermark/Model/EditorModels.swift \
  Sources/Mermark/Model/LineIndex.swift \
  Tests/LineIndexCheck/main.swift -o "$PROJECT_DIR/.build/line-index-check"
"$PROJECT_DIR/.build/line-index-check"

echo "Checking DocumentAnalysisCheck…"
env SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH="$MODULE_CACHE_DIR" \
  swiftc -swift-version 6 -parse-as-library \
  Sources/Mermark/Model/EditorModels.swift \
  Sources/Mermark/Model/DocumentAnalysis.swift \
  Tests/DocumentAnalysisCheck/main.swift -o "$PROJECT_DIR/.build/document-analysis-check"
"$PROJECT_DIR/.build/document-analysis-check"

echo "Checking EditorLifecycleCheck…"
env SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH="$MODULE_CACHE_DIR" \
  swiftc -swift-version 6 -parse-as-library \
  Sources/Mermark/Document/MarkdownDocument.swift \
  Sources/Mermark/Model/{AppTheme,EditorModels,LineIndex,DocumentAnalysis}.swift \
  Sources/Mermark/Editor/{MarkdownEditorView,HighlightScanner,MarkdownSyntaxHighlighter}.swift \
  Tests/EditorLifecycleCheck/main.swift -o "$PROJECT_DIR/.build/editor-lifecycle-check"
"$PROJECT_DIR/.build/editor-lifecycle-check"

echo "Checking PreviewCheck…"
env SDKROOT="$SDK_PATH" CLANG_MODULE_CACHE_PATH="$MODULE_CACHE_DIR" \
  swiftc -swift-version 6 -parse-as-library \
  Sources/Mermark/Preview/{PreviewRenderQueue,LocalResourceSchemeHandler}.swift \
  Tests/PreviewCheck/main.swift -o "$PROJECT_DIR/.build/preview-check"
"$PROJECT_DIR/.build/preview-check"

echo "Checking window layout persistence…"
/usr/bin/env \
  "SDKROOT=${SDK_PATH}" \
  "CLANG_MODULE_CACHE_PATH=${MODULE_CACHE_DIR}" \
  swiftc \
  -parse-as-library \
  Sources/Mermark/Model/EditorModels.swift \
  Sources/Mermark/UI/WindowLayoutStore.swift \
  Tests/LayoutStoreCheck/main.swift \
  -o "${LAYOUT_CHECK_BINARY}"
"${LAYOUT_CHECK_BINARY}"

echo "Checking theme store and syntax palettes…"
/usr/bin/env \
  "SDKROOT=${SDK_PATH}" \
  "CLANG_MODULE_CACHE_PATH=${MODULE_CACHE_DIR}" \
  swiftc \
  -swift-version 6 \
  -parse-as-library \
  Sources/Mermark/Model/AppTheme.swift \
  Sources/Mermark/App/ThemeManager.swift \
  Sources/Mermark/Editor/HighlightScanner.swift \
  Sources/Mermark/Editor/MarkdownSyntaxHighlighter.swift \
  Tests/ThemeStoreCheck/main.swift \
  -o "${PROJECT_DIR}/.build/theme-store-check"
"${PROJECT_DIR}/.build/theme-store-check"

echo "Checking update manager…"
/usr/bin/env \
  "SDKROOT=${SDK_PATH}" \
  "CLANG_MODULE_CACHE_PATH=${MODULE_CACHE_DIR}" \
  swiftc \
  -swift-version 6 \
  -parse-as-library \
  Sources/Mermark/Model/AppUpdateModels.swift \
  Sources/Mermark/App/UpdateManager.swift \
  Tests/UpdateManagerCheck/main.swift \
  -o "${PROJECT_DIR}/.build/update-manager-check"
"${PROJECT_DIR}/.build/update-manager-check"

echo "Building application bundle…"
"${SCRIPT_DIR}/build-app.sh"
codesign --verify --deep --strict "${PROJECT_DIR}/build/Mermark.app"

echo "All checks passed."
