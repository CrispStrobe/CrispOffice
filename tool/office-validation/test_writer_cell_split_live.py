"""Validate the DOCX cell split fixture in installed LibreOffice Writer."""

import argparse
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile


TABLE = "urn:oasis:names:tc:opendocument:xmlns:table:1.0"
NS = {"table": TABLE}


def verify_split(path):
    with ZipFile(path) as package:
        root = ET.fromstring(package.read("content.xml"))
    rows = root.findall(".//table:table/table:table-row", NS)
    if len(rows) != 4 or any(len(row) != 5 for row in rows):
        raise AssertionError("Writer changed the 4-row, 5-column grid")
    left, right = rows[0][0], rows[1][4]
    spans = tuple(
        cell.get(f"{{{TABLE}}}number-rows-spanned") for cell in (left, right)
    )
    if spans != ("4", "2"):
        raise AssertionError("Writer changed the vertical neighbor spans")
    middle = [cell for row in rows[1:3] for cell in list(row)[1:4]]
    if any(
        cell.tag != f"{{{TABLE}}}table-cell"
        or cell.get(f"{{{TABLE}}}number-columns-spanned")
        or cell.get(f"{{{TABLE}}}number-rows-spanned")
        for cell in middle
    ):
        raise AssertionError("The six split cells must be independent")
    if ["".join(cell.itertext()) for cell in middle] != ["Split content"] + [""] * 5:
        raise AssertionError("Writer moved or duplicated content from the split cell")
    for row in (rows[0], rows[3]):
        if row[1].get(f"{{{TABLE}}}number-columns-spanned") != "3":
            raise AssertionError("Writer changed an untouched horizontal span")
    print("LibreOffice kept the six cells, source content and both neighboring spans.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--soffice", default="soffice")
    parser.add_argument("fixture", type=Path)
    args = parser.parse_args()
    fixture = args.fixture.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="crisp-writer-cell-split-") as directory:
        output = Path(directory)
        subprocess.run(
            [
                args.soffice,
                f"-env:UserInstallation={(output / 'profile').as_uri()}",
                "--headless",
                "--convert-to",
                "odt",
                "--outdir",
                str(output),
                str(fixture),
            ],
            check=True,
            timeout=120,
        )
        verify_split(output / f"{fixture.stem}.odt")


if __name__ == "__main__":
    main()
