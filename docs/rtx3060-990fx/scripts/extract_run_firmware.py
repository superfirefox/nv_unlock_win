#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Extract GSP firmware and license files from an official NVIDIA .run package.

An NVIDIA .run file is a makeself archive: a shell header followed by a
zstd-compressed tar payload. This script reads the `skip=N` line from the
header, opens the payload, and writes only members whose name ends in
`gsp_*.bin` or `LICENSE`. It never executes the installer.

Because a .run package can contain several LICENSE files, the archive path is
flattened into the output name (for example
`firmware_gsp_ga10x.bin` or `usr_share_licenses_nvidia-utils_LICENSE`). The
SHA-256 of every written file is printed; compare it with the expected value
from the project manifest before using the file.

Usage:
    python extract_run_firmware.py NVIDIA-Linux-x86_64-610.43.03.run out_dir

Requires the `zstandard` package:
    python -m pip install zstandard
"""
import argparse
import hashlib
import io
import pathlib
import re
import sys
import tarfile

try:
    import zstandard
except ImportError:  # pragma: no cover - depends on the local environment
    sys.exit("zstandard is required: python -m pip install zstandard")

WANTED = re.compile(r"(^|/)(gsp_[^/]+\.bin|LICENSE)$")


def member_name(path: str) -> str:
    """Turn an archive path into a safe, collision-resistant file name."""
    parts = [part for part in pathlib.PurePosixPath(path).parts if part not in (".", "/", "")]
    if not parts:
        raise ValueError(f"empty archive path: {path!r}")
    return "_".join(parts)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=pathlib.Path, help="official NVIDIA .run file")
    parser.add_argument("dest", type=pathlib.Path, help="output directory")
    args = parser.parse_args()

    data = args.run.read_bytes()
    match = re.search(rb"^skip=(\d+)$", data[:20000], re.M)
    if not match:
        parser.exit(1, "not a makeself .run file: no skip= line in the header\n")

    skip = int(match.group(1))
    pos = 0
    try:
        for _ in range(skip - 1):
            pos = data.index(b"\n", pos) + 1
    except ValueError:
        parser.exit(1, "corrupt makeself header: skip= points past the file\n")

    payload = data[pos:]
    args.dest.mkdir(parents=True, exist_ok=True)
    reader = zstandard.ZstdDecompressor().stream_reader(io.BytesIO(payload))

    written = 0
    names = set()
    with tarfile.open(fileobj=reader, mode="r|") as archive:
        for member in archive:
            if not member.isfile() or not WANTED.search(member.name):
                continue
            name = member_name(member.name)
            if name in names:
                parser.exit(1, f"duplicate output name: {name}\n")
            names.add(name)
            stream = archive.extractfile(member)
            if stream is None:
                parser.exit(1, f"could not read archive member: {member.name}\n")
            blob = stream.read()
            out = args.dest / name
            out.write_bytes(blob)
            written += 1
            print(f"{hashlib.sha256(blob).hexdigest()}  {out}  ({len(blob)} B, from {member.name})")

    if not written:
        parser.exit(1, "no gsp_*.bin or LICENSE member found in the payload\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
