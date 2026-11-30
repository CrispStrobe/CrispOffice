"""Check table appearance and native row rules in installed LibreOffice Writer."""

import argparse
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile


W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
STYLE = "{urn:oasis:names:tc:opendocument:xmlns:style:1.0}"
FO = "{urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0}"


def read_xml(path, part):
    with ZipFile(path) as package:
        return ET.fromstring(package.read(part))


def pdf_words(path):
    data = subprocess.check_output(["pdftotext", "-bbox-layout", path, "-"])
    return list(ET.fromstring(data).iterfind(".//{*}word"))


def check_width(path):
    starts = {word.text: float(word.attrib["xMin"]) for word in pdf_words(path)}
    assert 79 < starts["Right"] - starts["Left"] < 81, starts


def check_colors(path):
    rendered = subprocess.check_output(["pdftoppm", "-r", "36", "-singlefile", path])
    pixels = rendered.split(b"\n", 3)[3]
    rgb = set(zip(pixels[0::3], pixels[1::3], pixels[2::3]))
    return {color for color in ("AA1100", "AA2200", "778899", "010203")
            if tuple(bytes.fromhex(color)) in rgb}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("--soffice", default="soffice")
    args = parser.parse_args()
    fixtures = args.fixtures.resolve(strict=True)

    with tempfile.TemporaryDirectory(prefix="crisp-writer-appearance-") as directory:
        work = Path(directory)

        def convert(output, output_type, *names):
            output.mkdir()
            subprocess.run([
                args.soffice, f"-env:UserInstallation={(work / 'profile').as_uri()}",
                "--headless", "--convert-to", output_type, "--outdir", str(output),
                *(str(fixtures / name) for name in names),
            ], check=True, timeout=120)

        docx_pdf = work / "docx-pdf"
        odt_pdf = work / "odt-pdf"
        resaved_docx = work / "docx"
        resaved_odt = work / "odt"
        convert(
            docx_pdf, "pdf", "conditional.docx", "conditional-disabled.docx", "relative.docx",
        )
        convert(
            odt_pdf, "pdf", "conditional.odt", "conditional-disabled.odt",
            "relative.odt", "row-rules.odt",
        )
        for folder in (docx_pdf, odt_pdf):
            words = {word.text for word in pdf_words(folder / "conditional.pdf")}
            assert {f"R{row}C{col}" for row in range(6) for col in range(5)} == words
            disabled = folder / "conditional-disabled.pdf"
            assert {word.text for word in pdf_words(disabled)} == words | {"edited"}
            assert check_colors(disabled) == {"010203"}
            check_width(folder / "relative.pdf")
            print(f"{folder.name} rendered colors: {', '.join(sorted(check_colors(folder / 'conditional.pdf')))}")
        assert check_colors(odt_pdf / "conditional.pdf") == {
            "AA1100", "AA2200", "778899", "010203",
        }
        check_width(odt_pdf / "row-rules.pdf")
        print("LibreOffice retained the direct fill after disabling conditional regions in DOCX and ODT.")

        convert(resaved_docx, "docx:Office Open XML Text", "relative.docx")
        convert(resaved_odt, "odt", "row-rules.odt")
        docx = read_xml(resaved_docx / "relative.docx", "word/document.xml")
        width = docx.find(f".//{W}tblW")
        assert width.get(f"{W}type") == "pct" and width.get(f"{W}w") == "2500"
        print("DOCX metadata retained by LibreOffice:", [
            name for name in ("tblCaption", "tblDescription")
            if docx.find(f".//{W}{name}") is not None
        ])

        odt = read_xml(resaved_odt / "row-rules.odt", "content.xml")
        assert any(e.get(f"{STYLE}rel-width") == "50%"
                   for e in odt.iter(f"{STYLE}table-properties"))
        rows = list(odt.iter(f"{STYLE}table-row-properties"))
        assert any(e.get(f"{STYLE}row-height") for e in rows)
        assert any(e.get(f"{STYLE}min-row-height") for e in rows)
        assert sum(e.get(f"{FO}keep-together") == "always" for e in rows) == 2
        print("LibreOffice preserved both formats' 50% width and the ODT row rules.")


if __name__ == "__main__":
    main()
