#!/usr/bin/env bash
# Run after resolving the editor's Flutter dependencies. No downloads or CI setup.
set -euo pipefail
if (( $# == 1 )); then
  echo 'Supply either no ZIPs or the original and successive restored exports.' >&2
  exit 2
fi
archives=''
for file in "$@"; do
  [[ "$file" = /* ]] || file="$PWD/$file"
  if [[ ! -r "$file" || ! -f "$file" || "$file" == *'|'* ]]; then
    echo "Expected a readable archive without a pipe in its path: $file" >&2
    exit 2
  fi
  archives="${archives:+$archives|}$file"
done
cd "$(dirname "$0")/.."
# Release the compiler and test VM between suites. No overlapping isolates.
for suite in transfer format dialog; do
  flags=()
  if [[ "$suite" == dialog && -n "$archives" ]]; then
    flags+=("--dart-define=CRISPZOT_GUI_ARCHIVES=$archives")
  fi
  flutter test --no-pub --concurrency=1 --reporter=expanded \
    "${flags[@]}" "test/word_zotero_${suite}_test.dart"
done
