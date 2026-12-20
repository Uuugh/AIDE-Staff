#!/usr/bin/env bash
set -euo pipefail

if [[ ! -f pubspec.yaml ]]; then
  echo "No pubspec.yaml found; not a Dart/Flutter package."
  exit 0
fi

command -v dart >/dev/null || { echo "dart is required" >&2; exit 1; }
dart format --output=none --set-exit-if-changed .
dart analyze
