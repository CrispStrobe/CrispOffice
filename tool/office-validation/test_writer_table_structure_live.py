"""Open split and joined DOCX reports in installed LibreOffice Writer."""

import argparse
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile


NS = {
    "table": "urn:oasis:names:tc:opendocument:xmlns:table:1.0",
}


def verify_tables(path, expected):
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
    if headers[0] is None or any(header is not None for header in headers[1:]):
        raise AssertionError(f"{path.name} has incorrect repeating headers")
    if "".join(headers[0].itertext()) != "Stock":
        raise AssertionError(f"{path.name} has incorrect header content")
    print(f"{path.name}: {len(tables)} table(s), four rows and the original header.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--soffice", default="soffice")
    parser.add_argument(
        "prefix", type=Path, help="CRISP_WRITER_TABLE_STRUCTURE_FIXTURE path"
    )
    args = parser.parse_args()
    fixtures = [
        Path(f"{args.prefix}-{suffix}.docx").resolve(strict=True)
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


if __name__ == "__main__":
    main()
