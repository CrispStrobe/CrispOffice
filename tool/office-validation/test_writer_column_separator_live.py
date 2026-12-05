"""Compare the continuous ODT column separator with LibreOffice Writer."""

import argparse
from itertools import groupby
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree


def rule_bounds(pdf, pdftoppm):
    ppm = subprocess.check_output(
        [pdftoppm, "-r", "144", "-singlefile", str(pdf)], timeout=60
    )
    magic, dimensions, maximum, pixels = ppm.split(b"\n", 3)
    assert magic == b"P6" and maximum == b"255", pdf
    width, height = map(int, dimensions.split())
    assert len(pixels) == width * height * 3, pdf
    color = bytes.fromhex("C00000")
    points = []
    offset = pixels.find(color)
    while offset >= 0:
        if offset % 3 == 0:
            pixel = offset // 3
            points.append((pixel % width, pixel // width))
        offset = pixels.find(color, offset + 1)
    assert points, f"{pdf}: the red column rule is missing"
    xs, ys = zip(*points)
    return min(xs) / 2, min(ys) / 2, max(xs) / 2, max(ys) / 2


def check_paragraphs(pdf, pdftotext):
    root = ElementTree.fromstring(
        subprocess.check_output([pdftotext, "-bbox", str(pdf), "-"], timeout=60)
    )
    page, = root.findall(".//{*}page")
    words = {word.text: float(word.attrib["yMin"]) for word in page.findall(".//{*}word")}
    assert words.keys() == {"Before", "LeftOne", "LeftTwo", "RightOne", "RightTwo", "After"}, pdf
    return words


def check_pattern(pdf, pdftoppm, pdftotext):
    # At 720 dpi a tenth of a point spans one pixel. Crop around the column
    # midpoint to keep memory use small even at that resolution.
    markup = subprocess.check_output([pdftotext, "-bbox", str(pdf), "-"], timeout=60)
    root = ElementTree.fromstring(markup)
    page, = root.findall(".//{*}page")
    x = round(float(page.attrib["width"]) * 5) - 25
    words = {word.text: float(word.attrib["yMin"]) for word in page.findall(".//{*}word")}
    start = int((words["LeftOne"] - 6) * 10)
    height = round(words["After"] * 10) - start
    ppm = subprocess.check_output(
        [
            pdftoppm, "-r", "720", "-x", str(x), "-y", str(start),
            "-W", "50", "-H", str(height), "-singlefile", str(pdf),
        ],
        timeout=60,
    )
    magic, dimensions, maximum, pixels = ppm.split(b"\n", 3)
    assert magic == b"P6" and maximum == b"255", pdf
    width, height = map(int, dimensions.split())
    rows = [
        any(
            pixels[i] > 170 and pixels[i + 1] < 140 and pixels[i + 2] < 140
            for i in range(y * width * 3, (y + 1) * width * 3, 3)
        )
        for y in range(height)
    ]
    return [len(list(run)) for painted, run in groupby(rows) if painted]


def verify_patterns(args, work):
    for pattern, expected in (("dotted", 120), ("dashed", 18), ("dot-dashed", 28)):
        stem = f"{args.prefix}-{pattern}"
        crisp = Path(f"{stem}-crisp.pdf")
        source = Path(f"{stem}.odt").resolve(strict=True)
        convert(args.soffice, work, source)
        native = work / f"{source.stem}.pdf"
        actual = check_pattern(crisp, args.pdftoppm, args.pdftotext)
        reference = check_pattern(native, args.pdftoppm, args.pdftotext)
        assert abs(len(actual) - expected) <= 1, (pattern, actual)
        if pattern == "dot-dashed":
            assert actual[1] >= 10 * actual[0], actual
            assert reference, native
        else:
            assert abs(len(actual) - len(reference)) <= 1, (pattern, actual, reference)
        print(f"{pattern}: CrispOffice {len(actual)} strokes, LibreOffice {len(reference)}.", flush=True)


def convert(soffice, work, source):
    subprocess.run(
        [
            soffice,
            f"-env:UserInstallation={(work / 'profile').as_uri()}",
            "--headless", "--convert-to", "pdf",
            "--outdir", str(work), str(source),
        ],
        check=True,
        timeout=120,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--soffice", default="soffice")
    parser.add_argument("--pdftoppm", default="pdftoppm")
    parser.add_argument("--pdftotext", default="pdftotext")
    parser.add_argument("--patterns", action="store_true", help="also check the patterned rules")
    parser.add_argument("prefix", type=Path, help="CRISP_WRITER_COLUMN_RULE_FIXTURE path")
    args = parser.parse_args()
    crisp = Path(f"{args.prefix}-crisp.pdf")
    source = Path(f"{args.prefix}.odt").resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="crisp-writer-column-rule-live-") as directory:
        work = Path(directory)
        convert(args.soffice, work, source)
        native = work / f"{source.stem}.pdf"
        actual = rule_bounds(crisp, args.pdftoppm)
        expected = rule_bounds(native, args.pdftoppm)
        assert all(abs(a - b) <= 0.5 for a, b in zip(actual, expected)), (actual, expected)
        crisp_text = check_paragraphs(crisp, args.pdftotext)
        native_text = check_paragraphs(native, args.pdftotext)
        assert all(abs(y - native_text[word]) <= 0.5 for word, y in crisp_text.items())
        print("Column rule and paragraph positions agree within half a point.", flush=True)
        if args.patterns:
            verify_patterns(args, work)


if __name__ == "__main__":
    main()
