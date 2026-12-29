"""Verify an acquired dataset archive against recorded publisher metadata."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
from zipfile import BadZipFile, ZipFile


def checksum(path: Path, algorithm: str) -> str:
    digest = hashlib.new(algorithm, usedforsecurity=False)
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--expected-bytes", type=int, required=True)
    parser.add_argument("--expected-md5", required=True)
    args = parser.parse_args()
    result = {
        "archive": str(args.archive),
        "bytes": args.archive.stat().st_size,
        "expected_bytes": args.expected_bytes,
        "md5": checksum(args.archive, "md5"),
        "expected_md5": args.expected_md5.lower(),
        "sha256": checksum(args.archive, "sha256"),
        "zip_members": None,
        "uncompressed_bytes": None,
        "zip_crc_error": None,
    }
    if result["bytes"] != args.expected_bytes or result["md5"] != args.expected_md5.lower():
        raise SystemExit(json.dumps({**result, "verified": False}, indent=2))
    try:
        with ZipFile(args.archive) as zipped:
            result["zip_members"] = len(zipped.infolist())
            result["uncompressed_bytes"] = sum(item.file_size for item in zipped.infolist())
            result["zip_crc_error"] = zipped.testzip()
    except BadZipFile as exc:
        raise SystemExit(f"archive is not a valid ZIP: {exc}") from exc
    result["verified"] = result["zip_crc_error"] is None
    print(json.dumps(result, indent=2))
    if not result["verified"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
