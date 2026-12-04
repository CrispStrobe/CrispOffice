#!/usr/bin/env python3
"""Check the SQLCipher asset and private Keychain identity before packaging."""

import argparse
import base64
import ctypes
import datetime
import json
from pathlib import Path
import platform
import plistlib
import subprocess
import sys


DART_DEFINE = "CRISPOFFICE_MAIL_ENCRYPTION"
SQLITE_ASSET = "package:sqlite3/src/ffi/libsqlite3.g.dart"
DART_ARCHITECTURES = {"arm64": "arm64", "x86_64": "x64"}


def check_dart_defines(config, expected_enabled):
    arguments = []
    for line in config.read_text().splitlines():
        if line.startswith("DART_DEFINES="):
            arguments.extend(line.removeprefix("DART_DEFINES=").split(","))
    if not arguments:
        raise ValueError("Flutter generated no DART_DEFINES to verify")
    values = [
        base64.b64decode(argument, validate=True).decode()
        for argument in arguments
    ]
    switches = [value for value in values if value.startswith(f"{DART_DEFINE}=")]
    if not expected_enabled and f"{DART_DEFINE}=true" not in switches:
        return
    if not expected_enabled:
        raise ValueError("use --mail-encryption to package encrypted Mail builds")
    if switches != [f"{DART_DEFINE}=true"]:
        raise ValueError(f"{DART_DEFINE} must be set exactly once to true")


def command(*args):
    result = subprocess.run(args, capture_output=True, check=True)
    return result.stdout


def resolve_asset(frameworks, manifest, arch):
    target = f"macos_{DART_ARCHITECTURES[arch]}"
    asset = manifest["native-assets"].get(target, {}).get(SQLITE_ASSET, [])
    if (len(asset) != 2 or asset[0] != "absolute"
            or not asset[1].startswith("@rpath/")):
        raise ValueError(f"{target} must map sqlite3 to a bundled @rpath asset")
    path = (frameworks / asset[1].removeprefix("@rpath/")).resolve()
    if not path.is_relative_to(frameworks.resolve()) or not path.is_file():
        raise ValueError(f"{target} sqlite3 asset must be inside Contents/Frameworks")
    return path


def probe_sqlcipher(path):
    library = ctypes.CDLL(str(path))
    database = ctypes.c_void_p()
    open_database = library.sqlite3_open
    open_database.argtypes = [ctypes.c_char_p, ctypes.POINTER(ctypes.c_void_p)]
    close_database = library.sqlite3_close
    close_database.argtypes = [ctypes.c_void_p]
    callback_type = ctypes.CFUNCTYPE(
        ctypes.c_int, ctypes.c_void_p, ctypes.c_int,
        ctypes.POINTER(ctypes.c_char_p), ctypes.POINTER(ctypes.c_char_p),
    )
    execute = library.sqlite3_exec
    execute.argtypes = [
        ctypes.c_void_p, ctypes.c_char_p, callback_type, ctypes.c_void_p,
        ctypes.c_void_p,
    ]
    rows = []

    @callback_type
    def receive_row(_, count, values, names):
        rows.append(values[0] if count else None)
        return 0

    try:
        if open_database(b":memory:", ctypes.byref(database)) != 0:
            raise ValueError("could not open bundled sqlite3")
        if (execute(database, b"PRAGMA cipher_version", receive_row, None, None)
                or len(rows) != 1 or not (rows[0] or b"").startswith(b"4.")):
            raise ValueError("bundled sqlite3 must report SQLCipher 4")
        version = rows[0].decode("ascii")
        rows.clear()
        if execute(database, b"""
            CREATE VIRTUAL TABLE probe USING fts5(body);
            INSERT INTO probe VALUES ('crisp');
            SELECT body FROM probe WHERE probe MATCH 'crisp';
        """, receive_row, None, None) or rows != [b"crisp"]:
            raise ValueError("bundled SQLCipher must support FTS5")
        return version
    finally:
        if database:
            close_database(database)


def verify_signed_identity(entitlements, profile, team, bundle_id):
    private_group = f"{team}.{bundle_id}"
    group_key = "keychain-access-groups"
    id_key = "com.apple.application-identifier"
    team_key = "com.apple.developer.team-identifier"
    if (entitlements.get(id_key) != private_group
            or entitlements.get(team_key) != team
            or entitlements.get(group_key) != [private_group]
            or entitlements.get("com.apple.security.app-sandbox") is not True):
        raise ValueError("signed app must claim its private Keychain access group")
    profile_entitlements = profile["Entitlements"]
    if (team not in profile["TeamIdentifier"]
            or profile_entitlements.get(id_key) != private_group
            or not {private_group, f"{team}.*"}.intersection(
                profile_entitlements.get(group_key, [])
            )):
        raise ValueError("embedded profile must authorize the private Keychain group")
    if profile["ExpirationDate"].replace(
        tzinfo=datetime.timezone.utc
    ) <= datetime.datetime.now(datetime.timezone.utc):
        raise ValueError("embedded provisioning profile has expired")


def verify_bundle(app, team):
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    app_id = info["CFBundleIdentifier"]
    identity = (
        f'anchor apple generic and identifier "{app_id}" '
        f'and certificate leaf[subject.OU] = "{team}"'
    )
    command(
        "/usr/bin/codesign", "--verify", "--deep", "--strict", "-R", f"={identity}", app,
    )
    entitlements = plistlib.loads(command(
        "/usr/bin/codesign", "-d", "--entitlements", "-", "--xml", app,
    ))
    profile = plistlib.loads(command(
        "/usr/bin/security", "cms", "-D", "-i", contents / "embedded.provisionprofile",
    ))
    verify_signed_identity(entitlements, profile, team, app_id)

    frameworks = contents / "Frameworks"
    executable = contents / "MacOS" / info["CFBundleExecutable"]
    manifest = json.loads((
        frameworks / "App.framework/Resources/flutter_assets/NativeAssetsManifest.json"
    ).read_text())
    architectures = command("/usr/bin/lipo", "-archs", executable).decode().split()
    if platform.machine() not in architectures:
        raise ValueError("a local app architecture is required for the SQLCipher probe")
    for arch in architectures:
        asset = resolve_asset(frameworks, manifest, arch)
        symbols = command("/usr/bin/nm", "-arch", arch, "-gU", asset).splitlines()
        if not any(line.split()[-1:] == [b"_sqlite3_key"] for line in symbols):
            raise ValueError(f"bundled {arch} sqlite3 is missing the SQLCipher key API")
        if arch == platform.machine():
            print(f"Bundled SQLCipher {probe_sqlcipher(asset)} with working FTS5 ({arch})")

    print("Signed app and embedded profile authorize the private Mail Keychain group")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    flags = modes.add_parser("flags")
    flags.add_argument("xcconfig", type=Path)
    flags.add_argument("enabled", type=int, choices=[0, 1])
    bundle = modes.add_parser("bundle")
    bundle.add_argument("app", type=Path)
    bundle.add_argument("team")
    args = parser.parse_args()
    try:
        if args.mode == "flags":
            check_dart_defines(args.xcconfig, args.enabled)
        else:
            verify_bundle(args.app, args.team)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        if isinstance(error, subprocess.CalledProcessError):
            detail = error.stderr.decode(errors="replace").strip()
        else:
            detail = str(error)
        sys.exit(f"Mail encryption verification failed: {detail}")


if __name__ == "__main__":
    main()
