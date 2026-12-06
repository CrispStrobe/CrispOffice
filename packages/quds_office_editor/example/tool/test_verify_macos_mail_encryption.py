"""Regression tests for the macOS Mail encryption packaging gate."""

import base64
import datetime
from pathlib import Path
import tempfile
import unittest

from verify_macos_mail_encryption import (
    check_dart_defines,
    resolve_asset,
    SQLITE_ASSET,
    verify_signed_identity,
)


class MailEncryptionPackagingTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def test_defines_match_explicit_packaging_opt_in(self):
        config = self.root / "Flutter-Generated.xcconfig"
        enabled = "CRISPOFFICE_MAIL_ENCRYPTION=true"
        disabled = "CRISPOFFICE_MAIL_ENCRYPTION=false"
        for defines, success, failure in (
            (["FLUTTER_BUILD_NAME=1.0.0"], 0, 1),
            ([disabled], 0, 1),
            ([enabled], 1, 0),
        ):
            with self.subTest(defines=defines):
                encoded = ",".join(
                    base64.b64encode(define.encode()).decode() for define in defines
                )
                config.write_text(f"DART_DEFINES={encoded}\n")
                check_dart_defines(config, success)
                with self.assertRaises(ValueError):
                    check_dart_defines(config, failure)
        encoded = ",".join(
            base64.b64encode(define.encode()).decode() for define in (disabled, enabled)
        )
        config.write_text(f"DART_DEFINES={encoded}\n")
        for requested_state in (0, 1):
            with self.assertRaises(ValueError):
                check_dart_defines(config, requested_state)

    def test_resolves_real_macos_framework_layout(self):
        frameworks = self.root / "Frameworks"
        version = frameworks / "sqlcipher.framework/Versions/A"
        version.mkdir(parents=True)
        executable = version / "sqlcipher"
        executable.touch()
        (frameworks / "sqlcipher.framework/sqlcipher").symlink_to(
            "Versions/A/sqlcipher"
        )
        manifest = {"native-assets": {"macos_x64": {
            SQLITE_ASSET: ["absolute", "@rpath/sqlcipher.framework/sqlcipher"],
        }}}
        self.assertEqual(
            resolve_asset(frameworks, manifest, "x86_64"), executable.resolve(),
        )
        with self.assertRaisesRegex(ValueError, "macos_arm64"):
            resolve_asset(frameworks, manifest, "arm64")
        external = self.root / "external"
        external.touch()
        (frameworks / "external").symlink_to(external)
        manifest["native-assets"]["macos_x64"][SQLITE_ASSET][1] = "@rpath/external"
        with self.assertRaisesRegex(ValueError, "inside Contents/Frameworks"):
            resolve_asset(frameworks, manifest, "x86_64")

    def test_requires_provisioned_private_keychain_group(self):
        team = "ABCD123456"
        bundle_id = "com.crispstrobe.crispoffice"
        private = f"{team}.{bundle_id}"
        id_key = "com.apple.application-identifier"
        team_key = "com.apple.developer.team-identifier"
        group_key = "keychain-access-groups"
        entitlements = {
            id_key: private,
            team_key: team,
            group_key: [private],
            "com.apple.security.app-sandbox": True,
        }
        profile = {
            "Entitlements": {id_key: private, group_key: [f"{team}.*"]},
            "TeamIdentifier": [team],
            "ExpirationDate": datetime.datetime(2099, 1, 1),
        }
        verify_signed_identity(entitlements, profile, team, bundle_id)
        shared = f"{team}.shared"
        with self.assertRaisesRegex(ValueError, "signed app"):
            verify_signed_identity(
                {**entitlements, group_key: [shared, private]}, profile, team, bundle_id,
            )
        profile["Entitlements"][group_key] = [f"{team}.another.app"]
        with self.assertRaisesRegex(ValueError, "embedded profile"):
            verify_signed_identity(entitlements, profile, team, bundle_id)
        profile["Entitlements"][group_key] = [private]
        profile["ExpirationDate"] = datetime.datetime(2000, 1, 1)
        with self.assertRaisesRegex(ValueError, "expired"):
            verify_signed_identity(entitlements, profile, team, bundle_id)


if __name__ == "__main__":
    unittest.main()
