"""Verify editable number formats and ROUND in LibreOffice Writer."""

import argparse
from pathlib import Path
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile

from test_writer_formula_exchange_live import convert, verify_text


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture", type=Path)
    parser.add_argument("resaved", type=Path)
    parser.add_argument("--soffice", default="soffice")
    parser.add_argument("--affixes", action="store_true",
                        help="Verify the currency and percentage fixture")
    args = parser.parse_args()
    source = args.fixture.resolve(strict=True)
    output = args.resaved.resolve()
    output.mkdir(parents=True, exist_ok=True)
    if args.affixes:
        filename = "affixes-changed.odt"
        before, after = b">8</text:span>", b">14</text:span>"
        original_text = "8 -000,25 € -12,50 % -1"
        changed_text = "14 000,50 € 25,00 % 2"
        field_count = 3
    else:
        filename = "numbers-changed.odt"
        before, after = b">1201</text:span>", b">1302</text:span>"
        original_text = "1201 1.201,38 2402.750 0001 -1200"
        changed_text = "1302 1.302,38 2604.750 0102 -1300"
        field_count = 4
    with tempfile.TemporaryDirectory(prefix="crisp-writer-number-formats-") as home:
        work = Path(home)
        changed = work / filename
        with ZipFile(source) as package, ZipFile(changed, "w") as edited:
            for part in package.infolist():
                data = package.read(part)
                if part.filename == "content.xml":
                    # Keep the old numeric and display caches until Writer recalculates.
                    assert data.count(before) == 1
                    data = data.replace(before, after)
                edited.writestr(part, data)
        convert(args.soffice, work, "pdf", work, source, changed)
        verify_text(work / f"{source.stem}.pdf", original_text)
        verify_text(changed.with_suffix(".pdf"), changed_text)
        convert(args.soffice, work, "odt:writer8", output, changed)
        with ZipFile(output / changed.name) as package:
            content = ET.fromstring(package.read("content.xml"))
            formulas = [
                value
                for cell in content.findall(".//{*}table-cell")
                for key, value in cell.attrib.items()
                if key.endswith("}formula")
            ]
        assert len(formulas) == field_count, formulas
        print(f"LibreOffice recalculated and resaved {field_count} editable fields.")


if __name__ == "__main__":
    main()
