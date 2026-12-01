#!/usr/bin/env python3
"""Validate release-candidate metadata and package publish dry-run evidence.

The checker never publishes. It expects exactly the two documented packaging
warnings as accepted project tradeoffs and rejects every other validation
warning, missing accepted warning, or error. Stable versions additionally
require the human interaction/colour release gates to have an explicit pass
verdict or a scoped maintainer waiver that applies to that version.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARTIFACT_DIR = ROOT / ".dart_tool" / "release-candidate"
PUBLISH_OUTPUT = ARTIFACT_DIR / "publish-dry-run-output.txt"
SUMMARY_OUTPUT = ARTIFACT_DIR / "release-candidate-summary.md"

GATES = {
    "colour": Path(
        "docs/issues/adaptive-theme-presentation/issues/"
        "41-colour-release-gate.md"
    ),
    "interaction": Path(
        "docs/issues/adaptive-theme-presentation/issues/"
        "42-interaction-release-gate.md"
    ),
}

ACCEPTED_WARNING_MARKERS = (
    'Your dependency on "termunicode" should allow more than one version.',
    'Rename the top-level "docs" directory to "doc".',
)


@dataclass(frozen=True)
class GateAssessment:
    status: str
    passed: bool
    waived: bool
    waiver_scope: str | None


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def metadata_field(
    path: Path,
    pattern: str,
    missing_message: str,
    failures: list[str],
) -> str | None:
    try:
        text = read_text(path)
    except OSError as error:
        failures.append(f"cannot read {path.relative_to(ROOT)}: {error}")
        return None
    match = re.search(pattern, text)
    if match is None:
        failures.append(missing_message)
        return None
    return match.group(1)


def package_version(failures: list[str]) -> str | None:
    return metadata_field(
        ROOT / "pubspec.yaml",
        r"(?m)^version:\s*([^\s#]+)",
        "pubspec.yaml does not declare a version",
        failures,
    )


def changelog_version(failures: list[str]) -> str | None:
    return metadata_field(
        ROOT / "CHANGELOG.md",
        r"(?m)^##\s+([^\s]+)",
        "CHANGELOG.md has no version heading",
        failures,
    )


def gate_state(path: Path) -> GateAssessment:
    text = read_text(ROOT / path)
    match = re.search(r"(?m)^Status:\s*([^\s]+)", text)
    status = match.group(1) if match is not None else "missing"
    lines = text.splitlines()
    passed = status == "resolved" and "Release gate verdict: pass" in lines
    waiver_scope = None
    scope_prefix = "Release waiver scope: stable "
    scope_suffix = " only"
    for line in lines:
        if line.startswith(scope_prefix) and line.endswith(scope_suffix):
            candidate = line[len(scope_prefix) : -len(scope_suffix)]
            if candidate:
                waiver_scope = candidate
                break
    waived = (
        status == "wontfix"
        and "Maintainer release waiver recorded" in text
        and waiver_scope is not None
    )
    return GateAssessment(status, passed, waived, waiver_scope)


def publish_dry_run() -> tuple[int | None, str]:
    try:
        result = subprocess.run(
            ["dart", "pub", "publish", "--dry-run"],
            cwd=ROOT,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return None, f"dart pub publish --dry-run could not complete: {error}\n"
    return result.returncode, result.stdout


def validate_publish_output(
    exit_code: int | None,
    output: str,
    version: str | None,
    failures: list[str],
) -> tuple[int, list[str]]:
    warnings = re.findall(r"(?m)^\*\s+(.+)$", output)
    notes: list[str] = []
    if exit_code is None:
        failures.append("publish dry run did not complete")
        return len(warnings), notes

    error_summary = re.search(r"Package has (\d+) errors?\.", output)
    error_section = re.search(
        r"Package validation found the following (?:\d+ )?errors?", output
    )
    has_validation_errors = (
        error_summary is not None or error_section is not None
    )
    if has_validation_errors:
        failures.append("publish dry run reports validation errors")

    if version is not None and f"Publishing trelis {version} to " not in output:
        failures.append(
            "publish dry run did not archive the pubspec version "
            f"trelis {version}"
        )

    if exit_code == 0:
        if warnings or "Package validation found the following" in output:
            failures.append(
                "publish dry run exited zero but still contains validation output"
            )
        else:
            failures.append(
                "publish dry run has no validation warnings; update the "
                "accepted-warning policy and release evidence before publishing"
            )
        return len(warnings), notes

    if exit_code != 65:
        failures.append(
            "publish dry run exited with unexpected code "
            f"{exit_code}; expected accepted-warning code 65"
        )
        return len(warnings), notes

    unexpected = [
        warning
        for warning in warnings
        if not any(
            warning.startswith(marker) for marker in ACCEPTED_WARNING_MARKERS
        )
    ]
    missing = [
        marker
        for marker in ACCEPTED_WARNING_MARKERS
        if not any(warning.startswith(marker) for warning in warnings)
    ]
    if unexpected:
        failures.append(
            "publish dry run has unaccepted warnings: " + "; ".join(unexpected)
        )
    if missing:
        failures.append(
            "publish dry run is missing expected accepted warnings: "
            + "; ".join(missing)
        )
    if len(warnings) != len(ACCEPTED_WARNING_MARKERS):
        failures.append(
            "publish dry run warning count is "
            f"{len(warnings)}, expected {len(ACCEPTED_WARNING_MARKERS)}"
        )
    if not re.search(
        rf"Package has {len(ACCEPTED_WARNING_MARKERS)} warnings\.", output
    ):
        failures.append("publish dry run does not summarize the accepted warnings")
    if (
        not has_validation_errors
        and not unexpected
        and not missing
        and len(warnings) == len(ACCEPTED_WARNING_MARKERS)
    ):
        notes.append(
            "publish dry run passed with only the two documented accepted warnings"
        )
    return len(warnings), notes


def validate_channel_documentation(
    version: str | None,
    stable: bool,
    failures: list[str],
) -> None:
    """Require release-channel wording to agree with the package version."""
    try:
        documents = {
            "README.md": read_text(ROOT / "README.md"),
            "docs/adaptive-theme-public-api-migration.md": read_text(
                ROOT / "docs/adaptive-theme-public-api-migration.md"
            ),
            "CHANGELOG.md": read_text(ROOT / "CHANGELOG.md"),
            "lib/trelis.dart": read_text(ROOT / "lib/trelis.dart"),
        }
    except OSError as error:
        failures.append(f"cannot read release-channel documentation: {error}")
        return

    if version is not None:
        channel = "stable" if stable else "prerelease"
        expected_line = f"Release channel: {channel} {version}"
        mismatched = [
            path
            for path, text in documents.items()
            if text.count(expected_line) != 1
        ]
        if mismatched:
            failures.append(
                f"release channel line `{expected_line}` is missing or "
                "duplicated in: " + ", ".join(mismatched)
            )

    if stable:
        offenders: list[str] = []
        current_prerelease_markers = (
            "This package is a prerelease.",
            "The package version is still a prerelease",
            "While the package version remains a prerelease",
            "This public API is **unstable**",
        )
        for path in (
            "README.md",
            "docs/adaptive-theme-public-api-migration.md",
            "lib/trelis.dart",
        ):
            normalized = re.sub(r"\s+", " ", documents[path])
            if any(marker in normalized for marker in current_prerelease_markers):
                offenders.append(path)
        first_entry_match = re.search(
            r"(?ms)^##\s+[^\s]+\s*\n(.*?)(?=^##\s+|\Z)",
            documents["CHANGELOG.md"],
        )
        first_entry = first_entry_match.group(1) if first_entry_match else ""
        if re.search(r"(?im)^Prerelease\.", first_entry):
            offenders.append("CHANGELOG.md")
        if offenders:
            failures.append(
                "stable release documentation still describes the package as a "
                "prerelease in: " + ", ".join(offenders)
            )


def main() -> int:
    failures: list[str] = []
    notes: list[str] = []
    version = package_version(failures)
    changelog = changelog_version(failures)

    if version is not None and changelog is not None and version != changelog:
        failures.append(
            f"pubspec version {version} does not match first CHANGELOG heading "
            f"{changelog}"
        )

    event_name = os.environ.get("RELEASE_EVENT_NAME", "")
    ref_name = os.environ.get("RELEASE_REF_NAME", "")
    if event_name == "push" and ref_name:
        expected_tag = f"v{version}"
        if version is not None and ref_name != expected_tag:
            failures.append(
                f"release tag {ref_name} does not match package version {expected_tag}"
            )

    stable = version is not None and "-" not in version
    gate_lines: list[str] = []
    unresolved_gates: list[str] = []
    waived_gates: list[str] = []
    for name, path in GATES.items():
        try:
            assessment = gate_state(path)
        except OSError as error:
            failures.append(f"cannot read {name} release gate {path}: {error}")
            assessment = GateAssessment("missing", False, False, None)
        if assessment.passed:
            state = "passed (explicit release-gate verdict)"
        elif assessment.waived:
            scope = assessment.waiver_scope or "unknown"
            if stable and scope != version:
                state = f"waiver scoped to stable {scope}, not this release"
                unresolved_gates.append(name)
            else:
                state = (
                    f"waived by maintainer for stable {scope} "
                    "(risk acceptance, not passed human evidence)"
                )
                waived_gates.append(name)
        elif assessment.status == "resolved":
            state = "resolved without an explicit passing release-gate verdict"
            unresolved_gates.append(name)
        elif assessment.status == "wontfix":
            state = "wontfix without a valid scoped maintainer waiver"
            unresolved_gates.append(name)
        else:
            state = "unresolved"
            unresolved_gates.append(name)
        gate_lines.append(
            f"{name}: {state} (tracker status `{assessment.status}`)"
        )

    if stable and unresolved_gates:
        failures.append(
            "stable release is blocked by unresolved human release gates: "
            + ", ".join(unresolved_gates)
        )
    elif stable and waived_gates:
        notes.append(
            "stable release proceeds under maintainer risk acceptance, "
            "not passed human evidence, for: " + ", ".join(waived_gates)
        )
    elif not stable and unresolved_gates:
        notes.append(
            "prerelease validation does not require the unresolved human gates: "
            + ", ".join(unresolved_gates)
        )

    validate_channel_documentation(version, stable, failures)

    exit_code, publish_output = publish_dry_run()
    ARTIFACT_DIR.mkdir(parents=True, exist_ok=True)
    PUBLISH_OUTPUT.write_text(publish_output, encoding="utf-8", newline="\n")
    warning_count, publish_notes = validate_publish_output(
        exit_code, publish_output, version, failures
    )
    notes.extend(publish_notes)

    sha = os.environ.get("GITHUB_SHA", "local working tree")

    summary = [
        "# Release candidate validation",
        "",
        f"- commit: `{sha}`",
        f"- package version: `{version or 'unknown'}`",
        f"- release channel: `{'stable' if stable else 'prerelease'}`",
        f"- release gate status: {'; '.join(gate_lines)}",
        f"- publish warnings: `{warning_count}`",
        f"- validation: `{'passed' if not failures else 'failed'}`",
        "",
        "## Notes",
        "",
    ]
    summary.extend(f"- {note}" for note in notes)
    if failures:
        summary.extend(["", "## Failures", ""])
        summary.extend(f"- {failure}" for failure in failures)
    summary.append("")
    SUMMARY_OUTPUT.write_text("\n".join(summary), encoding="utf-8", newline="\n")

    print(f"release candidate summary: {SUMMARY_OUTPUT.relative_to(ROOT)}")
    print(f"publish dry-run output: {PUBLISH_OUTPUT.relative_to(ROOT)}")
    for note in notes:
        print(f"NOTE: {note}")
    if failures:
        for failure in failures:
            print(f"ERROR: {failure}", file=sys.stderr)
        return 1
    print("release candidate validation: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
