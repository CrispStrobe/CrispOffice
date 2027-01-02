"""Stage the pinned standalone helper for Linux x86-64 packaging or local use."""
import argparse
import hashlib
import io
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile

RELEASE = "crispnlp-v3-classical-frames"
ARCHIVE = "crisp-ar-linux-x64.tar.gz"
SHA256 = "3c32b75a9f732f4854afa72341306674b7dd659a7eb334108a8ea422e125d925"
URL = f"https://github.com/CrispStrobe/CrispEmbed/releases/download/{RELEASE}/{ARCHIVE}"


def install(data, directory):
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise ValueError(f"Unexpected digest for {ARCHIVE}")
    directory.mkdir(parents=True, exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
        with tempfile.TemporaryDirectory(dir=directory) as tmp:
            files = ("crispnlp.LICENSE", "crisp-ar")
            for name in files:
                member = archive.getmember(name)
                if not member.isfile() or not member.size:
                    raise ValueError(f"Invalid {name}")
                target = Path(tmp) / name
                target.write_bytes(archive.extractfile(member).read())
                target.chmod(0o755 if name == "crisp-ar" else 0o644)
            for name in files:
                os.replace(Path(tmp) / name, directory / name)
    return directory / "crisp-ar"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--archive", type=Path, help="Local copy for offline staging")
    args = parser.parse_args()
    data = args.archive.read_bytes() if args.archive else subprocess.check_output(
        ["curl", "-fsSL", "--retry", "3", "--max-time", "120", URL]
    )
    print(install(data, args.directory.absolute()))


if __name__ == "__main__":
    main()
