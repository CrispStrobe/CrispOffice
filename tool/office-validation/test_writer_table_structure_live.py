"""Check DOCX table structure and rendered ODT styles in LibreOffice Writer."""

import argparse
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile


NS = {
    "table": "urn:oasis:names:tc:opendocument:xmlns:table:1.0",
}


def verify_tables(path, expected, expected_headers=None):
    with ZipFile(path) as package:
        root = ET.fromstring(package.read("content.xml"))
    tables = root.findall(".//table:table", NS)
    values = [
        [
            "".join(row.itertext())
            for row in table.findall(".//table:table-row", NS)
        ]
        for table in tables
    ]
    if values != expected:
        raise AssertionError(f"{path.name} has incorrect table rows: {values!r}")
    headers = [table.find("table:table-header-rows", NS) for table in tables]
    if expected_headers is None:
        expected_headers = ["Stock"] + [None] * (len(expected) - 1)
    actual_headers = [
        None if header is None else "".join(header.itertext()) for header in headers
    ]
    if actual_headers != expected_headers:
        raise AssertionError(f"{path.name} has incorrect repeating headers: {actual_headers!r}")
    print(f"{path.name}: {len(tables)} table(s) with the expected rows and headers.")


def verify_header_bands(pdf, expected):
    ppm = subprocess.check_output(
        ["pdftoppm", "-r", "72", "-singlefile", str(pdf)]
    )
    magic, dimensions, maximum, pixels = ppm.split(b"\n", 3)
    assert magic == b"P6" and maximum == b"255"
    width, height = map(int, dimensions.split())
    row_size = width * 3
    assert len(pixels) == row_size * height
    fill = bytes.fromhex("228844")
    filled_rows = set()
    for y in range(height):
        row = pixels[y * row_size : (y + 1) * row_size]
        if any(row[offset : offset + 3] == fill for offset in range(0, row_size, 3)):
            filled_rows.add(y)
    bands = sum(y - 1 not in filled_rows for y in filled_rows)
    assert bands == expected, f"{pdf.name}: expected {expected} header bands, got {bands}"
    text = subprocess.check_output(["pdftotext", str(pdf), "-"], text=True)
    assert set(text.split()) == {"Amber", "AmberValue", "Pear", "PearValue", "Zulu", "ZuluValue"}
    print(f"{pdf.name}: {bands} conditional header bands and all six cells.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--soffice", default="soffice")
    parser.add_argument(
        "prefix", type=Path, help="CRISP_WRITER_TABLE_STRUCTURE_FIXTURE path"
    )
    args = parser.parse_args()
    fixtures = [
        Path(f"{args.prefix}-{suffix}.docx").resolve(strict=True)
        for suffix in ("split", "joined", "copied-heading")
    ]
    styled = [
        Path(f"{args.prefix}-styled-{suffix}.odt").resolve(strict=True)
        for suffix in ("split", "joined")
    ]
    with tempfile.TemporaryDirectory(prefix="crisp-writer-structure-") as directory:
        work = Path(directory)
        subprocess.run(
            [
                args.soffice,
                f"-env:UserInstallation={(work / 'profile').as_uri()}",
                "--headless",
                "--convert-to",
                "odt",
                "--outdir",
                str(work),
                *map(str, fixtures),
            ],
            check=True,
            timeout=120,
        )
        verify_tables(
            work / f"{fixtures[0].stem}.odt", [["Stock", "Apples"], ["Pears", "Plums"]]
        )
        verify_tables(
            work / f"{fixtures[1].stem}.odt", [["Stock", "Apples", "Pears", "Plums"]]
        )
        verify_tables(
            work / f"{fixtures[2].stem}.odt",
            [["Stock", "Apples"], ["Stock", "Pears", "Plums"]],
            ["Stock", "Stock"],
        )
        subprocess.run(
            [
                args.soffice,
                f"-env:UserInstallation={(work / 'profile').as_uri()}",
                "--headless",
                "--convert-to",
                "pdf",
                "--outdir",
                str(work),
                *map(str, styled),
            ],
            check=True,
            timeout=120,
        )
        for fixture, bands in zip(styled, (2, 1), strict=True):
            verify_header_bands(work / f"{fixture.stem}.pdf", bands)


if __name__ == "__main__":
    main()
