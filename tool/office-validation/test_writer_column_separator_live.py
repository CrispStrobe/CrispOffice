"""Compare the continuous ODT column separator with LibreOffice Writer."""

import argparse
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--soffice", default="soffice")
    parser.add_argument("--pdftoppm", default="pdftoppm")
    parser.add_argument("--pdftotext", default="pdftotext")
    parser.add_argument("prefix", type=Path, help="CRISP_WRITER_COLUMN_RULE_FIXTURE path")
    args = parser.parse_args()
    crisp = Path(f"{args.prefix}-crisp.pdf")
    source = Path(f"{args.prefix}.odt").resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="crisp-writer-column-rule-live-") as directory:
        work = Path(directory)
        subprocess.run(
            [
                args.soffice,
                f"-env:UserInstallation={(work / 'profile').as_uri()}",
                "--headless", "--convert-to", "pdf",
                "--outdir", str(work), str(source),
            ],
            check=True,
            timeout=120,
        )
        native = work / f"{source.stem}.pdf"
        actual = rule_bounds(crisp, args.pdftoppm)
        expected = rule_bounds(native, args.pdftoppm)
        assert all(abs(a - b) <= 0.5 for a, b in zip(actual, expected)), (actual, expected)
        crisp_text = check_paragraphs(crisp, args.pdftotext)
        native_text = check_paragraphs(native, args.pdftotext)
        assert all(abs(y - native_text[word]) <= 0.5 for word, y in crisp_text.items())
        print("Column rule and paragraph positions agree within half a point.", flush=True)


if __name__ == "__main__":
    main()
