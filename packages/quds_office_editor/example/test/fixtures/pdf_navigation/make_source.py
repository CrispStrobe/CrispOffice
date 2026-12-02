from pathlib import Path


def stream(commands):
    content = "\n".join(commands).encode("ascii")
    return f"<< /Length {len(content)} >>\nstream\n".encode() + content + b"\nendstream"


def text(x, y, value, size=17):
    return f"BT /F1 {size} Tf 1 0 0 1 {x} {y} Tm ({value}) Tj ET"


objects = [
    "<< /Type /Catalog /Pages 2 0 R /Outlines 11 0 R /Names << /Dests 17 0 R >> /PageLabels 18 0 R >>",
    "<< /Type /Pages /Count 4 /Kids [3 0 R 4 0 R 5 0 R 6 0 R] /MediaBox [0 0 612 792] /Resources << /Font << /F1 7 0 R >> >> >>",
    "<< /Type /Page /Parent 2 0 R /Contents 8 0 R /Annots [20 0 R 21 0 R] >>",
    "<< /Type /Page /Parent 2 0 R /CropBox [20 30 570 700] /Rotate 90 /Contents 9 0 R >>",
    "<< /Type /Page /Parent 2 0 R /Contents 10 0 R >>",
    "<< /Type /Page /Parent 2 0 R /Contents 22 0 R >>",
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    stream([
        text(44, 730, "CrispOffice PDF navigation fixture", 25),
        text(44, 690, "Page i - cover"),
        "0.88 0.94 1 rg 44 625 270 28 re f 44 560 270 28 re f",
        "0 0.24 0.58 rg",
        text(50, 633, "Jump to named rotated section"),
        text(50, 568, "Fit marked rectangle"),
    ]),
    stream([
        text(44, 668, "Page ii - cropped and rotated"),
        "0.89 0.96 0.89 rg 62 420 258 112 re f",
        "0 0.25 0 rg",
        text(72, 507, "Named destination starts here"),
        "0.2 0.38 0.6 RG 2 w 82 440 190 44 re S",
        text(90, 456, "Fit rectangle target"),
    ]),
    stream([
        text(44, 730, "Page Section-1", 25),
        text(44, 690, "Go To by physical page 3 selects this page"),
    ]),
    "<< /Type /Outlines /First 12 0 R /Last 16 0 R /Count 2 >>",
    "<< /Title (Contents) /Parent 11 0 R /First 13 0 R /Last 15 0 R /Next 16 0 R /Count -3 >>",
    "<< /Title (Named section) /Parent 12 0 R /Dest (Named section) /Next 14 0 R >>",
    "<< /Title (Fit rectangle) /Parent 12 0 R /Prev 13 0 R /Dest (Fit region) /Next 15 0 R >>",
    "<< /Title (Final page) /Parent 12 0 R /Prev 14 0 R /Dest (Fit final page) >>",
    "<< /Title (Back to cover) /Parent 11 0 R /Prev 12 0 R /Dest [3 0 R /Fit] >>",
    "<< /Names [(Fit final page) [6 0 R /Fit] (Fit region) [4 0 R /FitR 80 436 278 488] (Named section) << /D [4 0 R /XYZ 72 510 1.5] >>] >>",
    "<< /Kids [19 0 R] >>",
    "<< /Limits [0 3] /Nums [0 << /S /r >> 2 << /P (Section-) /S /D >> 3 << /P (3) >>] >>",
    "<< /Type /Annot /Subtype /Link /Rect [44 625 314 653] /Border [0 0 0] /Dest (Named section) >>",
    "<< /Type /Annot /Subtype /Link /Rect [44 560 314 588] /Border [0 0 0] /A << /S /GoTo /D (Fit region) >> >>",
    stream([
        text(44, 730, "Page 3 - final page", 25),
        text(44, 690, "Go To by label 3 selects this page"),
    ]),
]

output = bytearray(b"%PDF-1.7\n%\xd0\xd4\xc5\xd8\n")
offsets = [0]
for index, body in enumerate(objects, 1):
    offsets.append(len(output))
    output.extend(f"{index} 0 obj\n".encode())
    output.extend(body.encode() if isinstance(body, str) else body)
    output.extend(b"\nendobj\n")
xref = len(output)
output.extend(f"xref\n0 {len(offsets)}\n0000000000 65535 f \n".encode())
for offset in offsets[1:]:
    output.extend(f"{offset:010d} 00000 n \n".encode())
output.extend(f"trailer\n<< /Size {len(offsets)} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode())
Path(__file__).with_name("source.pdf").write_bytes(output)
