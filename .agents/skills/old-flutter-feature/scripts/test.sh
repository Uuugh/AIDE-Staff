#!/usr/bin/env bash
set -euo pipefail

if [[ ! -f pubspec.yaml ]]; then
  echo "No pubspec.yaml found; not a Flutter project."
  exit 0
fi

command -v flutter >/dev/null || { echo "flutter is required" >&2; exit 1; }
flutter test "$@"
