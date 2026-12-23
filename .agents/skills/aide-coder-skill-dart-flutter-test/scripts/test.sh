#!/bin/sh
set -eu

if [ ! -f pubspec.yaml ]; then
  echo "No pubspec.yaml found; not a Dart/Flutter package."
  exit 0
fi

mode=flutter
if [ "${1:-}" = "--dart" ]; then
  mode=dart
  shift
fi

case "$mode" in
  dart)
    command -v dart >/dev/null || { echo "dart is required" >&2; exit 1; }
    dart test "$@"
    ;;
  flutter)
    command -v flutter >/dev/null || { echo "flutter is required" >&2; exit 1; }
    flutter test "$@"
    ;;
esac
