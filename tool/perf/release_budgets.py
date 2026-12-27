"""Check the dedicated Linux runner's release metrics, failing on missing data."""
import json
import math
from pathlib import Path
import sys


def check(document, typing):
    def metric(name, value, low, high):
        if type(value) not in (int, float) or not math.isfinite(value) or not low <= value <= high:
            raise ValueError(f'{name} = {value!r} outside [{low}, {high}]')
        print(f'{name} = {value}')

    metric('paragraphs', document['paragraphs'], 1200, 1200)
    metric('pages', document['pages'], 2, 1000)
    for fmt in ('docx', 'xlsx', 'pptx'):
        metric(fmt, document['roundTripPages'][fmt], 1, 1000)
    metric('round trip and pagination (ms)', document['elapsedMs'], 1, 60000)
    metric('peak engine RSS (MiB)', document['peakRssMiB'], 1, 1536)
    metric('keystrokes', typing['keystrokes'], 300, 10000)
    metric('debug handler p95 (ms)', typing['handlerMs']['p95'], 0, 300)
    metric('debug frame p95 (ms)', typing['frameMs']['p95'], 0, 40)


def read_typing(log):
    reports = [json.loads(line.split('TYPING_BENCHMARK ', 1)[1])
               for line in log.splitlines() if 'TYPING_BENCHMARK {' in line]
    if len(reports) != 1:
        raise ValueError('Expected exactly one complete typing benchmark')
    return reports[0]


if __name__ == '__main__':
    check(json.loads(Path(sys.argv[1]).read_text()), read_typing(Path(sys.argv[2]).read_text()))
