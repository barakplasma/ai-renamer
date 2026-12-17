#!/usr/bin/env python3
"""Builds one PyPI wheel per release binary in dist/, like ruff and uv do.

Each wheel puts the binary in the scripts folder, so pip installs it as
`ai-renamer` on PATH with no Python launcher in between. Only the standard
library is used. Usage: python3 ci/build-wheels.py VERSION
"""
import base64
import hashlib
import re
import struct
import sys
import tarfile
import zipfile
from pathlib import Path

NAME = "ai-renamer"  # The PyPI project name.
MODULE = "ai_renamer"
ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"


def pep440(version):
    """2.1.0 stays, 2.1.0-rc.1 becomes 2.1.0rc1, like the npm next tag."""
    match = re.fullmatch(r"(\d+\.\d+\.\d+)(?:-(alpha|beta|rc)\.?(\d+))?", version)
    if not match:
        sys.exit(f"Cannot turn {version} into a Python version.")
    release, kind, number = match.groups()
    return release + ({"alpha": "a", "beta": "b", "rc": "rc"}[kind] + number if kind else "")


def glibc_tag(binary, machine):
    """The newest glibc symbol version the binary asks for."""
    newest = max((int(minor) for minor in re.findall(rb"GLIBC_2\.(\d+)", binary)), default=17)
    return f"manylinux_2_{newest}_{machine}"


def macos_tag(binary, machine):
    """The minimum macOS from the Mach-O LC_BUILD_VERSION or LC_VERSION_MIN_MACOSX command."""
    magic, _, _, _, ncmds = struct.unpack_from("<IiiII", binary)
    if magic != 0xFEEDFACF:
        sys.exit("Not a 64-bit Mach-O binary.")
    offset = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", binary, offset)
        if cmd == 0x32:  # LC_BUILD_VERSION: platform, minos
            minos = struct.unpack_from("<I", binary, offset + 12)[0]
            break
        if cmd == 0x24:  # LC_VERSION_MIN_MACOSX: version
            minos = struct.unpack_from("<I", binary, offset + 8)[0]
            break
        offset += size
    else:
        sys.exit("The binary does not say which macOS it needs.")
    major, minor = minos >> 16, (minos >> 8) & 0xFF
    if major >= 11:
        minor = 0
    return f"macosx_{major}_{minor}_{machine}"


def platform_tag(target, binary):
    system, arch = target.split("-")
    if system == "linux":
        return glibc_tag(binary, {"amd64": "x86_64", "arm64": "aarch64"}[arch])
    return macos_tag(binary, {"amd64": "x86_64", "arm64": "arm64"}[arch])


def record_line(path, data):
    digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()
    return f"{path},sha256={digest},{len(data)}"


def build(target, binary, version, readme, license_text):
    tag = f"py3-none-{platform_tag(target, binary)}"
    dist_info = f"{MODULE}-{version}.dist-info"
    metadata = "\n".join([
        "Metadata-Version: 2.4",
        f"Name: {NAME}",
        f"Version: {version}",
        "Summary: AI-assisted file renaming CLI with rollback",
        "License-Expression: GPL-3.0-only",
        "License-File: LICENSE",
        "Project-URL: Source, https://github.com/barakplasma/ai-renamer",
        "Requires-Python: >=3.8",
        "Description-Content-Type: text/markdown",
        "", readme])
    files = [
        (f"{MODULE}/__init__.py", f'"""ai-renamer is installed as a program: run `ai-renamer`."""\n__version__ = "{version}"\n'.encode(), 0o644),
        (f"{MODULE}-{version}.data/scripts/ai-renamer", binary, 0o755),
        (f"{dist_info}/licenses/LICENSE", license_text, 0o644),
        (f"{dist_info}/METADATA", metadata.encode(), 0o644),
        (f"{dist_info}/WHEEL", f"Wheel-Version: 1.0\nGenerator: ai-renamer build-wheels\nRoot-Is-Purelib: false\nTag: {tag}\n".encode(), 0o644),
    ]
    record = "\n".join([record_line(path, data) for path, data, _ in files] + [f"{dist_info}/RECORD,,", ""])
    files.append((f"{dist_info}/RECORD", record.encode(), 0o644))
    out = DIST / "pypi" / f"{MODULE}-{version}-{tag}.whl"
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as wheel:
        for path, data, mode in files:
            info = zipfile.ZipInfo(path, date_time=(1980, 1, 1, 0, 0, 0))
            info.external_attr = (0o100000 | mode) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            wheel.writestr(info, data)
    print(out.name)


def main():
    if len(sys.argv) != 2:
        sys.exit("Usage: build-wheels.py VERSION")
    version = pep440(sys.argv[1])
    readme = (ROOT / "README.md").read_text()
    license_text = (ROOT / "LICENSE").read_bytes()
    archives = sorted(DIST.glob("ai-renamer-*.tar.gz"))
    if not archives:
        sys.exit("No release archives in dist/.")
    for archive in archives:
        target = archive.name[len("ai-renamer-"):-len(".tar.gz")]
        with tarfile.open(archive) as tar:
            binary = tar.extractfile("ai-renamer").read()
        build(target, binary, version, readme, license_text)


if __name__ == "__main__":
    main()
