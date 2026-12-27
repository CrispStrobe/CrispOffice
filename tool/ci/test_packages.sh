#!/usr/bin/env bash
# Checks the given Dart and Flutter packages one after another on a single runner and
# reports every failing package, not only the first.
set -euo pipefail
export PYTHONPATH="$(cd "$(dirname "$0")" && pwd)"
cd "$(dirname "$0")/../../packages"
if (( !$# )); then
  names=$(python3 -c 'from plan import LIGHT; print(*LIGHT)')
  read -ra packages <<< "$names"
  set -- "${packages[@]}"
fi
failed=()
for package in "$@"; do
  echo "::group::$package"
  # A subshell on the left of || suppresses errexit inside it.
  set +e
  (
    set -e
    cd "$package"
    case $package in
      crisp_link_safety) dart pub get ;;
      crisp_link_safety_flutter) flutter pub get ;;
    esac
    case $package in
      quds_mail_ui | crisp_link_safety_flutter)
        flutter analyze --no-pub
        flutter test --no-pub
        exit 0 ;;
    esac
    case $package in quds_tasks_* | crispoffice_*)
      dart format --output=none --set-exit-if-changed lib test ;;
    esac
    dart analyze --fatal-infos
    dart test
    if [[ $package == crisp_marker || $package == crisp_language ]]; then
      dart test --platform node
    fi
    if [[ $package == quds_mail_transport ]]; then
      dart test --platform node test/ews_unsupported_test.dart \
        test/ews_configuration_test.dart test/unsupported_test.dart \
        test/cloud_unsupported_test.dart
    fi
    if [[ $package == quds_tasks_* && -f test/compile/portable_import.dart ]]; then
      mkdir -p build/ci
      dart compile js test/compile/portable_import.dart -o build/ci/portable.js
      node -e 'globalThis.self = globalThis; require("./build/ci/portable.js")'
    fi
  )
  status=$?
  set -e
  if (( status != 0 )); then failed+=("$package"); fi
  echo '::endgroup::'
done
if ((${#failed[@]})); then
  echo "::error::Failed: ${failed[*]}"
  exit 1
fi
