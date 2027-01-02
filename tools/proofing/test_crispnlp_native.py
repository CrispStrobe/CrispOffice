"""Model-free packaging tests. Real helper smoke tests run during packaging."""

import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import crispnlp_native as nlp


class DesktopTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name)
        self.src = self.work / "source"
        for name in ("LICENSE", "ggml/LICENSE", "src/core/third_party/ryu/LICENSE-Apache2",
                     "src/core/third_party/unicode/LICENSE"):
            file = self.src / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(name)

    def test_windows_and_linux_install_beside_executable(self):
        for system, name in (("Windows", "crisp-ar.exe"), ("Linux", "crisp-ar")):
            with self.subTest(system=system), patch.object(nlp, "run"):
                binary = self.work / system / ("Release" if system == "Windows" else "") / name
                binary.parent.mkdir(parents=True, exist_ok=True)
                binary.write_bytes(b"binary")
                target = self.work / "app"
                with patch.object(nlp, "smoke") as smoke:
                    nlp.package(self.src, self.work, target, system, [system])
                smoke.assert_called_once_with(binary)
                self.assertEqual((target / name).read_bytes(), b"binary")
                notice = (target / "crispnlp.LICENSE").read_text()
                for text in (nlp.EMBED, nlp.GGML, "Ryu", "Unicode"):
                    self.assertIn(text, notice)

    def test_mac_universal_and_resource_layout(self):
        dest = self.work / "Office.app/Contents/MacOS"
        (self.work / "crisp-ar").write_bytes(b"universal")
        with patch.object(nlp, "run") as run, patch.object(nlp, "smoke"):
            nlp.package(self.src, self.work, dest, "Darwin", ["arm64", "x86_64"])
        self.assertIn("-DCMAKE_OSX_ARCHITECTURES=arm64", run.call_args_list[0].args)
        self.assertIn("-DCMAKE_OSX_ARCHITECTURES=x86_64", run.call_args_list[2].args)
        self.assertEqual(run.call_args_list[4].args[:2], ("lipo", "-create"))
        self.assertEqual(run.call_args_list[5].args[:4], ("lipo", "-verify_arch", "arm64", "x86_64"))
        self.assertEqual((dest / "crisp-ar").read_bytes(), b"universal")
        self.assertTrue((dest.parent / "Resources/crispnlp.LICENSE").exists())
        self.assertFalse((dest / "crispnlp.LICENSE").exists())

    def test_rejects_bad_ranking_before_replacing_helper(self):
        target = self.work / "crisp-ar"
        target.write_bytes(b"original")
        with patch.object(nlp, "run"), patch.object(nlp.subprocess, "check_output", return_value=b"[]") as call:
            with self.assertRaisesRegex(ValueError, "mood"):
                nlp.package(self.src, self.work, self.work, "Linux", ["x86_64"])
        self.assertEqual(json.loads(call.call_args.kwargs["input"])[0]["text"], "لم")
        self.assertEqual(target.read_bytes(), b"original")

    def test_wrong_submodule_ref_aborts(self):
        with patch.object(nlp, "run"), patch.object(nlp.subprocess, "check_output", return_value="outdated"):
            with self.assertRaisesRegex(ValueError, "ggml"):
                nlp.checkout(self.src)


if __name__ == "__main__":
    unittest.main()
