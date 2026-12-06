#!/usr/bin/env python3
"""Report whether the pubspec version already exists on pub.dev.

The release workflow uses this to keep tag-triggered publishes idempotent:
re-running a tag workflow after a successful publish (or after the manually
published first version of a package) is a no-op rather than a failure.
Writes ``already_published`` to the GitHub Actions output file.
"""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    match = re.search(
        r"(?m)^version:\s*([^\s#]+)",
        (ROOT / "pubspec.yaml").read_text(encoding="utf-8"),
    )
    if match is None:
        print("pubspec.yaml does not declare a version", file=sys.stderr)
        return 1
    version = match.group(1)
    name_match = re.search(
        r"(?m)^name:\s*([^\s#]+)",
        (ROOT / "pubspec.yaml").read_text(encoding="utf-8"),
    )
    if name_match is None:
        print("pubspec.yaml does not declare a package name", file=sys.stderr)
        return 1
    package = name_match.group(1)

    url = f"https://pub.dev/api/packages/{package}/versions/{version}"
    try:
        with urllib.request.urlopen(url, timeout=30) as response:
            status = response.status
    except urllib.error.HTTPError as error:
        if error.code == 404:
            status = 404
        else:
            print(f"pub.dev version query failed: HTTP {error.code}", file=sys.stderr)
            return 1
    except urllib.error.URLError as error:
        print(f"pub.dev version query failed: {error}", file=sys.stderr)
        return 1

    already = "true" if status == 200 else "false"
    if status == 200:
        print(f"{package} {version} is already published; publish step skipped")
    elif status == 404:
        print(f"{package} {version} is not yet published; publish step runs")
    else:
        print(f"unexpected pub.dev status {status}", file=sys.stderr)
        return 1

    output_file = os.environ.get("GITHUB_OUTPUT")
    if output_file:
        with open(output_file, "a", encoding="utf-8") as handle:
            handle.write(f"already_published={already}\n")
    print(f"already_published={already}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
