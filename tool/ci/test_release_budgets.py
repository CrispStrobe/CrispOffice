import contextlib
import io
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'perf'))
from release_budgets import check, read_typing
sys.path.pop(0)


class ReleaseTest(unittest.TestCase):
    def test_metrics_and_regressions(self):
        doc = dict(paragraphs=1200, pages=30, elapsedMs=2000, peakRssMiB=300,
                   roundTripPages=dict(docx=1, xlsx=2, pptx=2))
        keys = dict(keystrokes=300, handlerMs=dict(p95=20), frameMs=dict(p95=10))
        with contextlib.redirect_stdout(io.StringIO()):
            check(doc, keys)
            for key, value in [('peakRssMiB', 1600), ('pages', 1), ('elapsedMs', 65000)]:
                with self.assertRaises(ValueError):
                    check({**doc, key: value}, keys)
            for name, limit in [('handlerMs', 300), ('frameMs', 40)]:
                check(doc, {**keys, name: {'p95': limit}})
                for cost in [limit + 0.01, float('nan'), -1, None]:
                    with self.assertRaises(ValueError):
                        check(doc, {**keys, name: {'p95': cost}})

    def test_log_cannot_silently_omit_measurement(self):
        report = '00:01 TYPING_BENCHMARK {"keystrokes":300}\n'
        self.assertEqual(read_typing(report)['keystrokes'], 300)
        for log in ['', report * 2]:
            with self.assertRaises(ValueError):
                read_typing(log)
