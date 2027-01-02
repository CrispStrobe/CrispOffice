"""Build the pinned standalone CrispNLP helper for the host desktop package."""

import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

EMBED = "7a5d5590206cda1b51da57cf711474a831291434"
GGML = "1954f130d2ba20a40cd026b321edb61603b67906"


def run(*cmd, **kwargs):
    subprocess.run(cmd, check=True, **kwargs)


def checkout(src):
    # Sparse fetch avoids checking out the model conversion and evaluation tree.
    run("git", "init", "--quiet", src)
    git = ["git", "-C", src]
    run(*git, "remote", "add", "origin", "https://github.com/CrispStrobe/CrispEmbed.git")
    run(*git, "sparse-checkout", "set", "--no-cone", "/src/", "/tools/arabic_nlp/", "/ggml", "/LICENSE", "/.gitmodules")
    run(*git, "fetch", "--depth=1", "--filter=blob:none", "origin", EMBED)
    run(*git, "checkout", "--detach", EMBED)
    if subprocess.check_output([*git, "rev-parse", "HEAD:ggml"], text=True).strip() != GGML:
        raise ValueError("Unexpected ggml revision")
    run(*git, "submodule", "update", "--init", "--depth=1", "ggml")


def build(src, out, system, arch):
    flags = [
        "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_TESTING=OFF", "-DBUILD_SHARED_LIBS=OFF",
        "-DGGML_NATIVE=OFF", "-DGGML_OPENMP=OFF", "-DGGML_METAL=OFF",
        "-DGGML_BLAS=OFF",
    ]
    # No AVX2 requirement for a generic desktop archive.
    flags.extend(f"-DGGML_{flag}=OFF" for flag in ("AVX", "AVX2", "FMA", "F16C", "BMI2", "SSE42"))
    if system == "Windows":
        flags.extend(["-A", "x64", "-DCMAKE_CXX_FLAGS=/EHsc /utf-8 /DNOMINMAX /bigobj"])
    elif system == "Darwin":
        flags.extend([f"-DCMAKE_OSX_ARCHITECTURES={arch}", "-DCMAKE_OSX_DEPLOYMENT_TARGET=13.0"])
    run("cmake", "-S", src / "tools/arabic_nlp", "-B", out, *flags)
    run("cmake", "--build", out, "--config", "Release", "--target", "crisp-ar", "--parallel", "2")
    return out / ("Release/crisp-ar.exe" if system == "Windows" else "crisp-ar")


def smoke(helper):
    # Exercise Arabic UTF-8 literals as well as stdin/stdout without any weights.
    span = [
        {"text": "لم", "analyses": [{"diac": "لَمْ", "pos": "part_neg"}]},
        {"text": "يحصل", "analyses": [
            {"lex": "حَصَل", "pos": "verb", "mod": "i", "diac": "يَحْصُلُ"},
            {"lex": "حَصَل", "pos": "verb", "mod": "j", "diac": "يَحْصُلْ"},
        ]},
    ]
    result = subprocess.check_output(
        [helper, "--rank-classical"], timeout=20,
        input=(json.dumps(span, ensure_ascii=False) + "\n").encode(),
    )
    if json.loads(result) != [[0, "mood-governor"], [1, "jussive"]]:
        raise ValueError("CrispNLP failed the Arabic mood check")


def notice(src):
    parts = [
        (f"CrispEmbed {EMBED}", "LICENSE"),
        (f"ggml {GGML}", "ggml/LICENSE"),
        ("Ryu, Copyright 2018 Ulf Adams", "src/core/third_party/ryu/LICENSE-Apache2"),
        ("Unicode", "src/core/third_party/unicode/LICENSE"),
    ]
    return "\n\n".join(f"{title}\n{(src / path).read_text(encoding='utf-8')}" for title, path in parts)


def package(src, work, destination, system, arches):
    binaries = [build(src, work / arch, system, arch) for arch in arches]
    if system == "Darwin" and len(binaries) > 1:
        helper = work / "crisp-ar"
        run("lipo", "-create", *binaries, "-output", helper)
    else:
        helper = binaries[0]
    if system == "Darwin":
        run("lipo", "-verify_arch", *arches, helper)
        run("codesign", "--force", "--sign", "-", helper)
    smoke(helper)
    license_text = notice(src)
    # Keep non-executable resources outside the app's signed MacOS directory.
    resources = destination.parent / "Resources" if system == "Darwin" and destination.name == "MacOS" else destination
    destination.mkdir(parents=True, exist_ok=True)
    resources.mkdir(parents=True, exist_ok=True)
    (resources / "crispnlp.LICENSE").write_text(license_text, encoding="utf-8")
    target = destination / helper.name
    with tempfile.TemporaryDirectory(dir=destination) as tmp:
        staged = Path(tmp) / helper.name
        shutil.copyfile(helper, staged)
        staged.chmod(0o755)
        os.replace(staged, target)
    print(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="Directory containing the Studio or CLI executable")
    parser.add_argument("--universal", action="store_true", help="Build both Intel and Apple Silicon on macOS")
    args = parser.parse_args()
    system = platform.system()
    if system not in ("Darwin", "Linux", "Windows") or (args.universal and system != "Darwin"):
        parser.error("Use a supported desktop host. --universal requires macOS.")
    arches = ["arm64", "x86_64"] if args.universal else [platform.machine()]
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        src = work / "source"
        checkout(src)
        package(src, work, args.destination.absolute(), system, arches)


if __name__ == "__main__":
    main()
