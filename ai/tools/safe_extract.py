"""Verify and extract a ZIP without overwriting an existing dataset tree."""
from __future__ import annotations

import argparse
from pathlib import Path, PurePosixPath
from zipfile import ZipFile


def verify_members(names: list[str]) -> None:
    for name in names:
        member = PurePosixPath(name.replace("\\", "/"))
        if member.is_absolute() or ".." in member.parts or (member.parts and ":" in member.parts[0]):
            raise ValueError(f"unsafe ZIP member path: {name!r}")


def extract(archive: Path, destination: Path) -> None:
    if destination.exists() and any(destination.iterdir()):
        raise FileExistsError(f"refusing to overwrite non-empty directory: {destination}")
    with ZipFile(archive) as zipped:
        verify_members(zipped.namelist())
        corrupt_member = zipped.testzip()
        if corrupt_member:
            raise ValueError(f"ZIP CRC check failed for {corrupt_member}")
        destination.mkdir(parents=True, exist_ok=True)
        zipped.extractall(destination)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    extract(args.archive, args.destination)
    print(f"verified and extracted {args.archive} to {args.destination}")


if __name__ == "__main__":
    main()
