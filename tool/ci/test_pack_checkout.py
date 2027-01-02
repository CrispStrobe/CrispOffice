"""Protect the exact thesaurus bytes on Windows from a Linux CI runner."""
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PackCheckoutTest(unittest.TestCase):
    def test_windows_checkout_preserves_manifest_and_compiler_bytes(self):
        for path in ('packages/quds_office_editor/assets/thesaurus/en/manifest.json',
                     'packages/quds_office_editor/assets/thesaurus/de/manifest.json',
                     'tools/thesaurus/build_packs.py'):
            with self.subTest(path=path):
                def git(*args):
                    return subprocess.check_output(['git', *args], cwd=ROOT)

                blob = git('cat-file', 'blob', ':' + path)
                checkout = git('-c', 'core.autocrlf=true', 'cat-file', '--filters', ':' + path)
                self.assertEqual(blob, checkout, f'Checkout changed bytes in {path}')
