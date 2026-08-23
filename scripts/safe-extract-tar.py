#!/usr/bin/python3
# SPDX-License-Identifier: Apache-2.0
"""Extract an uncompressed tar stream after strict path and link validation."""

from __future__ import annotations

import argparse
import os
from pathlib import Path, PurePosixPath
import sys
import tarfile


def fail(message: str) -> None:
    print(f"safe-extract-tar: {message}", file=sys.stderr)
    raise SystemExit(1)


def normalized_member_path(name: str) -> PurePosixPath:
    while name.startswith("./"):
        name = name[2:]
    path = PurePosixPath(name)
    if not name or name == ".":
        return PurePosixPath(".")
    if path.is_absolute() or ".." in path.parts:
        fail(f"unsafe archive path: {name!r}")
    return path


def is_under(path: PurePosixPath, prefix: PurePosixPath | None) -> bool:
    if path == PurePosixPath("."):
        return True
    if prefix is None:
        return True
    return path == prefix or prefix in path.parents


def is_allowed_member(path: PurePosixPath, prefix: PurePosixPath | None) -> bool:
    if is_under(path, prefix):
        return True
    # Tar archives normally contain the parent directory entries before the
    # selected subtree. They are harmless and needed for mode preservation.
    return prefix is not None and path in prefix.parents


def ensure_filesystem_destination(root: Path, path: PurePosixPath) -> None:
    destination = (root / str(path)).resolve(strict=False)
    try:
        destination.relative_to(root)
    except ValueError:
        fail(f"archive path escapes extraction root: {path}")


def validate_link(
    member: tarfile.TarInfo,
    member_path: PurePosixPath,
    prefix: PurePosixPath | None,
) -> None:
    target = PurePosixPath(member.linkname)
    if target.is_absolute():
        fail(f"absolute archive link is not allowed: {member.name} -> {member.linkname}")

    if member.issym():
        resolved = member_path.parent.joinpath(target)
    else:
        resolved = target

    collapsed: list[str] = []
    for part in resolved.parts:
        if part in ("", "."):
            continue
        if part == "..":
            if not collapsed:
                fail(f"archive link escapes extraction root: {member.name} -> {member.linkname}")
            collapsed.pop()
        else:
            collapsed.append(part)

    target_path = PurePosixPath(*collapsed)
    if not is_under(target_path, prefix):
        fail(f"archive link leaves the allowed payload tree: {member.name} -> {member.linkname}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("destination")
    parser.add_argument("--prefix", help="Only extract this archive path and its children")
    args = parser.parse_args()

    root = Path(args.destination).resolve()
    root.mkdir(parents=True, exist_ok=True)
    prefix = normalized_member_path(args.prefix) if args.prefix else None

    with tarfile.open(fileobj=sys.stdin.buffer, mode="r|") as archive:
        for member in archive:
            member_path = normalized_member_path(member.name)
            if not is_allowed_member(member_path, prefix):
                fail(f"unexpected archive path: {member.name!r}")
            if member.isdev() or member.isfifo():
                fail(f"special device/FIFO entry is not allowed: {member.name!r}")
            if member.issym() or member.islnk():
                validate_link(member, member_path, prefix)
            ensure_filesystem_destination(root, member_path)

            # Ownership from a downloaded package is deliberately ignored.
            archive.extract(member, path=root, set_attrs=True, numeric_owner=False)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
