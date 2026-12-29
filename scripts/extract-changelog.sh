#!/bin/zsh
set -euo pipefail

if [[ $# -lt 1 || -z "${1:-}" ]]; then
  echo "Usage: $0 <version>" >&2
  exit 1
fi

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
CHANGELOG_FILE="${PROJECT_DIR}/CHANGELOG.md"
TARGET_VERSION="${1#v}"

if [[ ! -f "${CHANGELOG_FILE}" ]]; then
  exit 0
fi

awk -v target="${TARGET_VERSION}" '
  BEGIN {
    in_section = 0
  }
  /^##[[:space:]]+/ {
    if (in_section) {
      exit
    }
    heading = $0
    sub(/^##[[:space:]]+/, "", heading)
    if (heading ~ "^\\[" target "\\]([[:space:]]|$)" ||
        heading ~ "^v?" target "([[:space:]]|$)") {
      in_section = 1
      next
    }
  }
  in_section {
    lines[++count] = $0
  }
  END {
    start = 1
    while (start <= count && lines[start] ~ /^[[:space:]]*$/) start++
    end = count
    while (end >= start && lines[end] ~ /^[[:space:]]*$/) end--
    for (i = start; i <= end; i++) {
      print lines[i]
    }
  }
' "${CHANGELOG_FILE}"
