"""Small offline checks for the administrator's Linux staging command."""
import hashlib
import io
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import install_crispnlp_linux as runtime


class InstallTest(unittest.TestCase):
    def test_digest_failure_preserves_existing_helper(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            helper = directory / "crisp-ar"
            helper.write_bytes(b"existing")
            with self.assertRaises(ValueError):
                runtime.install(b"unexpected", directory)
            self.assertEqual(helper.read_bytes(), b"existing")

    def test_installs_only_helper_and_notice(self):
        archive = io.BytesIO()
        with tarfile.open(fileobj=archive, mode="w:gz") as bundle:
            for name in ("crisp-ar", "crispnlp.LICENSE", "extra"):
                data = name.encode()
                member = tarfile.TarInfo(name)
                member.size = len(data)
                bundle.addfile(member, io.BytesIO(data))
        payload = archive.getvalue()
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            with patch.object(runtime, "SHA256", hashlib.sha256(payload).hexdigest()):
                helper = runtime.install(payload, directory)
            self.assertEqual(helper.read_bytes(), b"crisp-ar")
            self.assertEqual((directory / "crispnlp.LICENSE").read_bytes(), b"crispnlp.LICENSE")
            self.assertFalse((directory / "extra").exists())


if __name__ == "__main__":
    unittest.main()
