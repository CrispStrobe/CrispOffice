#!/usr/bin/env bash
# Qualify the package's pinned SQLCipher native asset in an isolated pub project.
set -euo pipefail

packages="$(cd "$(dirname "$0")/../.." && pwd)"
workspace="$(mktemp -d "${TMPDIR:-/tmp}/quds-mail-cipher.XXXXXX")"
trap 'find "$workspace" -depth -delete' EXIT

for package in quds_mail_store quds_mail_core quds_office_engine legacy_doc_parser; do
  mkdir "$workspace/$package"
  sed '/^resolution: workspace$/d' "$packages/$package/pubspec.yaml" \
    > "$workspace/$package/pubspec.yaml"
  ln -s "$packages/$package/lib" "$workspace/$package/lib"
done

mkdir "$workspace/quds_mail_store/test"
cp "$packages/quds_mail_store/test/native_cipher_test.dart" "$workspace/quds_mail_store/test/"
cat >> "$workspace/quds_mail_store/pubspec.yaml" <<'YAML'

hooks:
  user_defines:
    sqlite3:
      source: sqlcipher
YAML

cd "$workspace/quds_mail_store"
"${DART_BIN:-dart}" pub get
if [[ "$(uname -s)" == Darwin ]]; then
  mkdir bin
  cp "$packages/quds_mail_store/tool/cipher_cutover_fixture.dart" bin/
  "${DART_BIN:-dart}" build cli --target bin/cipher_cutover_fixture.dart     --output "$workspace/crash-fixture"
  export CRISP_MAIL_CIPHER_CRASH_FIXTURE="$workspace/crash-fixture/bundle/bin/cipher_cutover_fixture"
fi
CRISP_MAIL_REQUIRE_SQLCIPHER=1 "${DART_BIN:-dart}" test test/native_cipher_test.dart
