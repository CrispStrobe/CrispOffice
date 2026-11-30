"""Compare shared DOCX stroke rendering in CrispOffice and LibreOffice Writer."""

import argparse
from pathlib import Path
import subprocess
import tempfile


def check_border(pdf):
    ppm = subprocess.check_output(["pdftoppm", "-r", "144", "-singlefile", pdf])
    magic, size, depth, pixels = ppm.split(b"\n", 3)
    width, height = map(int, size.split())
    assert magic == b"P6" and depth == b"255"
    assert len(pixels) == width * height * 3
    red_columns = set()
    red_rows = set()
    for row in range(height):
        start = row * width * 3
        for col in range(width):
            offset = start + col * 3
            red, green, blue = pixels[offset:offset + 3]
            assert not (blue >= 200 and blue > red + 50 and blue > green + 50), pdf
            if red >= 200 and red > green + 50 and red > blue + 50:
                red_columns.add(col)
                red_rows.add(row)
    assert 3 <= len(red_columns) <= 5 and len(red_rows) >= 35, pdf
    assert max(red_columns) - min(red_columns) + 1 == len(red_columns), pdf


def pdf_text(pdf):
    return " ".join(
        subprocess.check_output(["pdftotext", "-layout", pdf, "-"]).decode().split()
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("--soffice", default="soffice")
    args = parser.parse_args()
    fixtures = args.fixtures.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="crisp-writer-shared-borders-") as folder:
        output = Path(folder)
        subprocess.run([
            args.soffice, f"-env:UserInstallation={(output / 'profile').as_uri()}",
            "--headless", "--convert-to", "pdf", "--outdir", str(output),
            str(fixtures / "shared-border.docx"), str(fixtures / "conditional.docx"),
        ], check=True, timeout=120)
        check_border(fixtures / "crisp-shared-border.pdf")
        check_border(output / "shared-border.pdf")
        assert pdf_text(fixtures / "conditional.docx.pdf") == "4 3 1"
        print("CrispOffice and LibreOffice rendered one red border and zero blue strokes.")
        print(f"LibreOffice DOCX conditional output: {pdf_text(output / 'conditional.pdf')}")


if __name__ == "__main__":
    main()
