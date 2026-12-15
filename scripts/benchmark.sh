#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

if [[ "${1:-}" == "--help" ]]; then
  print "Usage: $0 --suite editor|preview|all [--baseline] [--samples N]"
  print "       $0 --validate report.json"
  print "--baseline selects the original cursor query. Highlighting always uses the compiled sources."
  exit 0
fi

out="$PWD/.build/performance"
mkdir -p "$out" "$PWD/.build/module-cache"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
if [[ -z "${SDKROOT:-}" ]]; then
  sdk="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  [[ -d "$sdk" ]] || sdk="$(xcrun --sdk macosx --show-sdk-path)"
  export SDKROOT="$sdk"
fi

sources=(Sources/Mermark/Model/EditorModels.swift Sources/Mermark/Editor/MarkdownSyntaxHighlighter.swift)
flags=(-O -parse-as-library -swift-version 6 -target "$(uname -m)-apple-macosx13.0")
if [[ -f Sources/Mermark/Model/LineIndex.swift ]]; then
  sources+=(Sources/Mermark/Model/LineIndex.swift)
  flags+=(-D USE_LINE_INDEX)
fi
if [[ -f Sources/Mermark/Editor/HighlightScanner.swift ]]; then
  sources+=(Sources/Mermark/Editor/{HighlightScanner,MarkdownEditorView}.swift Sources/Mermark/Document/MarkdownDocument.swift)
  flags+=(-D USE_HIGHLIGHT_SCANNER)
fi
if [[ -f Sources/Mermark/Model/DocumentAnalysis.swift ]]; then
  sources+=(Sources/Mermark/Model/DocumentAnalysis.swift)
  flags+=(-D USE_DOCUMENT_ANALYSIS)
fi
sources+=(Tests/PerformanceCheck/*.swift)
export BENCH_BUILD_VERSION="$(plutil -extract CFBundleShortVersionString raw App/Info.plist)-$(plutil -extract CFBundleVersion raw App/Info.plist)"
export BENCH_TOOLCHAIN="$(swiftc --version)"
export BENCH_FLAGS="${(j: :)flags}"
export BENCH_SOURCES="$(shasum -a 256 "${sources[@]}" Sources/Mermark/Resources/{*.html,*.js,*.css,vendor/*} | shasum -a 256 | cut -d ' ' -f 1)"
swiftc "${flags[@]}" "${sources[@]}" -o "$out/benchmark"
exec "$out/benchmark" "$@"
