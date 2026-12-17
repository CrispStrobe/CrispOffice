#!/usr/bin/env bash
set -euo pipefail

platform="$1"
bundle=com.crispstrobe.crispoffice
version=1.0.0
build_number=54
if [[ "$platform" == ios ]]; then build_number=55; fi
studio="$GITHUB_WORKSPACE/packages/quds_office_editor/example"
scratch="$(mktemp -d "$RUNNER_TEMP/crispoffice-store.XXXXXX")"
keychain="$scratch/signing.keychain-db"
key_folder="$HOME/.appstoreconnect/private_keys"
export ASC_KEY_PATH="$key_folder/AuthKey_$ASC_KEY_ID.p8"
profile_locations=()
simulator=""

cleanup() {
  if [[ -n "$simulator" ]]; then xcrun simctl shutdown "$simulator" >/dev/null 2>&1 || :; fi
  for profile_location in "${profile_locations[@]}"; do rm -f "$profile_location"; done
  security delete-keychain "$keychain" >/dev/null 2>&1 || :
  rm -f "$ASC_KEY_PATH"
  rm -rf "$scratch"
}
trap cleanup EXIT
umask 077
mkdir -p "$key_folder"
printf '%s' "$ASC_KEY_P8_BASE64" | base64 -D > "$ASC_KEY_PATH"
apple_platform=MAC_OS
if [[ "$platform" == ios ]]; then apple_platform=IOS; fi
uploaded="$(python3 "$GITHUB_WORKSPACE/.github/apple_release.py" uploaded "$apple_platform")"
if [[ "$uploaded" == true ]]; then
  echo "Apple already has $apple_platform build $build_number"
  exit 0
fi
printf '%s' "$DIST_P12" | base64 -D > "$scratch/distribution.p12"
keychain_password="$(openssl rand -hex 24)"
echo "::add-mask::$keychain_password"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$scratch/distribution.p12" -k "$keychain" -P "$DIST_PASSWORD" \
  -T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/security >/dev/null
rm -f "$scratch/distribution.p12"
security set-key-partition-list -S apple-tool:,apple:,codesign:,productsign: \
  -s -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
unset keychain_password ASC_KEY_P8_BASE64 DIST_P12 DIST_PASSWORD
APPLE_SIGN_SHA1="$(security find-identity -v -p codesigning "$keychain" | awk '/Apple Distribution:/ {print $2}')"
[[ "$APPLE_SIGN_SHA1" =~ ^[0-9A-F]{40}$ ]]
export APPLE_SIGN_SHA1

cd "$studio"
case "$platform" in
  macos)
    printf '%s' "$MAC_PROFILE" | base64 -D > "$scratch/macos.provisionprofile"
    unset MAC_PROFILE
    installer="$(security find-identity -v "$keychain" | awk '/3rd Party Mac Developer Installer:|Mac Installer Distribution:/ {print $2}')"
    [[ "$installer" =~ ^[0-9A-F]{40}$ ]]
    QUDS_SIGN_IDENTITY="$APPLE_SIGN_SHA1" QUDS_INSTALLER_IDENTITY="$installer" \
      QUDS_SIGN_KEYCHAIN="$keychain" QUDS_PROVISIONING_PROFILE="$scratch/macos.provisionprofile" \
      QUDS_SIGN_OUTPUT="$scratch/signed" tool/build_macos_app.sh \
      --sign appstore --build-name "$version" --build-number "$build_number"
    app="$scratch/signed/CrispOffice.app"
    package=("$scratch/signed/"*.pkg)
    codesign --verify --deep --strict --verbose=2 "$app"
    pkgutil --check-signature "${package[0]}"
    app_path="$PWD/build/macos/Build/Products/Release/CrispOffice.app"
    open -n "$app_path"
    sleep 15
    pgrep -f "^$app_path/Contents/MacOS/CrispOffice( |$)"
    ;;
  ios)
    unset MAC_PROFILE
    python3 "$GITHUB_WORKSPACE/.github/apple_release.py" ios-profile "$scratch/ios.mobileprovision"
    unset IOS_PROFILE_BASE64
    security cms -D -i "$scratch/ios.mobileprovision" > "$scratch/profile.plist"
    uuid="$(/usr/libexec/PlistBuddy -c 'Print UUID' "$scratch/profile.plist")"
    [[ "$uuid" =~ ^[0-9A-Fa-f-]{36}$ ]]
    for folder in "$HOME/Library/MobileDevice/Provisioning Profiles" "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"; do
      mkdir -p "$folder"
      if [[ ! -e "$folder/$uuid.mobileprovision" ]]; then
        cp "$scratch/ios.mobileprovision" "$folder/$uuid.mobileprovision"
        profile_locations+=("$folder/$uuid.mobileprovision")
      fi
    done
    python3 - "$scratch" "$bundle" <<'PYTHON'
import os
import plistlib
from pathlib import Path
import sys

scratch = Path(sys.argv[1])
bundle = sys.argv[2]
with (scratch / "profile.plist").open("rb") as source:
    profile = plistlib.load(source)
team = os.environ["ASC_TEAM_ID"]
if profile["Entitlements"]["application-identifier"] != f"{team}.{bundle}":
    raise SystemExit("Provisioning profile does not match the CrispOffice iOS app")
with (scratch / "ExportOptions.plist").open("wb") as target:
    plistlib.dump({"method": "app-store-connect", "teamID": team,
                  "signingStyle": "manual", "signingCertificate": os.environ["APPLE_SIGN_SHA1"],
                  "manageAppVersionAndBuildNumber": False,
                  "provisioningProfiles": {bundle: profile["UUID"]}}, target)
PYTHON
    export PATH="$PATH:/usr/bin"
    flutter config --no-enable-swift-package-manager
    flutter build ios --simulator --debug --no-pub --build-name "$version" --build-number "$build_number"
    simulator="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print(next(item["udid"] for sdk in sorted(d,reverse=True) if "iOS-" in sdk for item in d[sdk] if item["name"].startswith("iPhone")))' )"
    xcrun simctl boot "$simulator"
    xcrun simctl bootstatus "$simulator" -b
    xcrun simctl install "$simulator" build/ios/iphonesimulator/Runner.app
    xcrun simctl launch "$simulator" "$bundle"
    sleep 15
    xcrun simctl spawn "$simulator" launchctl list | grep -F "$bundle"
    xcrun simctl shutdown "$simulator"
    simulator=""
    flutter build ios --release --config-only --no-codesign --no-pub \
      --build-name "$version" --build-number "$build_number"
    env -u GEM_HOME -u GEM_PATH -u RUBYOPT pod install --project-directory=ios
    PATH="/usr/bin:$PATH" xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner \
      -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
      -archivePath "$scratch/Runner.xcarchive" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
      FLUTTER_BUILD_NAME="$version" FLUTTER_BUILD_NUMBER="$build_number" clean archive
    PATH="/usr/bin:$PATH" xcodebuild -exportArchive -archivePath "$scratch/Runner.xcarchive" \
      -exportPath "$scratch/signed" -exportOptionsPlist "$scratch/ExportOptions.plist"
    package=("$scratch/signed/"*.ipa)
    unzip -q "${package[0]}" -d "$scratch/check"
    bundle_path=("$scratch/check/Payload/"*.app)
    codesign --verify --deep --strict --verbose=2 "${bundle_path[0]}"
    ;;
esac
[[ ${#package[@]} -eq 1 && -f "${package[0]}" ]]
uploaded="$(python3 "$GITHUB_WORKSPACE/.github/apple_release.py" uploaded "$apple_platform")"
if [[ "$uploaded" == true ]]; then
  echo "Apple already has $apple_platform build $build_number"
  exit 0
fi
xcrun altool --validate-app -f "${package[0]}" --type "$platform" \
  --apple-id "$ASC_APP_ID" --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
xcrun altool --upload-package "${package[0]}" --type "$platform" --apple-id "$ASC_APP_ID" \
  --bundle-id "$bundle" --bundle-version "$build_number" --bundle-short-version-string "$version" \
  --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID"
