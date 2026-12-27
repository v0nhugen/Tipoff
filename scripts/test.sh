#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$(mktemp -d "${TMPDIR:-/tmp}/tipoff-tests.XXXXXX")"
trap 'rm -rf "$BUILD"' EXIT
SOURCES=()
for source in "$ROOT/macos/"*.swift; do
  if [[ "$(basename "$source")" != "main.swift" ]]; then
    SOURCES+=("$source")
  fi
done
xcrun swiftc "${SOURCES[@]}" "$ROOT/tests/"*.swift \
  -framework PDFKit -framework AppKit -framework WebKit \
  -module-cache-path "$BUILD/module-cache" -o "$BUILD/tests"
"$BUILD/tests" "$ROOT/tests/fixtures" "$@"
