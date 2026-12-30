import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from plan import JOBS, LIGHT, read_packages

ROOT = Path(__file__).resolve().parents[2]


class PackageRunnerTest(unittest.TestCase):
    def run_packages(self, failure):
        with tempfile.TemporaryDirectory() as folder:
            dart = Path(folder) / 'dart'
            dart.write_text('#!/bin/sh\necho "${PWD##*/} $*"\n'
                            'if [ "${PWD##*/}" = crispoffice_cli ] && [ "$1" = "$FAIL" ]; '
                            'then exit 42; fi\n')
            dart.chmod(0o755)
            return subprocess.run(
                ['bash', str(ROOT / 'tool/ci/test_packages.sh'),
                 'crispoffice_cli', 'quds_mail_core'],
                env=dict(os.environ, PATH=folder + os.pathsep + os.environ['PATH'], FAIL=failure),
                text=True, capture_output=True)

    def test_failure_is_reported_and_next_package_still_runs(self):
        for command in ('format', 'analyze', 'test'):
            with self.subTest(command=command):
                run = self.run_packages(command)
                self.assertEqual(run.returncode, 1, run)
                self.assertIn('::error::Failed: crispoffice_cli', run.stdout)
                self.assertIn('quds_mail_core test', run.stdout)

    def test_success(self):
        run = self.run_packages('')
        self.assertEqual(run.returncode, 0, run)

    def test_packages_with_tests_have_a_runner(self):
        covered = set(LIGHT).union(*JOBS.values())
        for name, (directory, _) in read_packages(ROOT).items():
            if any((ROOT / directory / 'test').rglob('*_test.dart')):
                self.assertIn(name, covered)

    def test_studio_discovers_all_tests(self):
        ci = (ROOT / '.github/workflows/ci.yml').read_text()
        studio = ci.split('\n  studio:\n')[1].split('\n  packages:\n')[0]
        self.assertIn('run: flutter test --no-pub test\n', studio)
