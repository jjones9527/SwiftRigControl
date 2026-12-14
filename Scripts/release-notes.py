#!/usr/bin/env python3
"""Print the CHANGELOG.md section for a release tag.

Usage: release-notes.py v1.5.0 [CHANGELOG.md]

Exits non-zero if the changelog has no dated, non-empty section for the
tag, which stops the release workflow before anything is published.
"""
import pathlib
import re
import sys


def release_notes(changelog: str, tag: str) -> str:
    version = re.escape(tag.removeprefix("v"))
    match = re.search(
        rf"^## \[{version}\] - \d{{4}}-\d{{2}}-\d{{2}}[^\n]*\n(.*?)(?=^## \[|\Z)",
        changelog,
        re.MULTILINE | re.DOTALL,
    )
    if not match or not match.group(1).strip():
        raise ValueError(f"CHANGELOG.md has no dated section with content for {tag}")
    return match.group(1).strip() + "\n"


if __name__ == "__main__":
    path = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "CHANGELOG.md")
    try:
        sys.stdout.write(release_notes(path.read_text(encoding="utf-8"), sys.argv[1]))
    except ValueError as error:
        sys.exit(str(error))
