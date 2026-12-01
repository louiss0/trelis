#!/usr/bin/env python3

import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from tool import check_release_candidate as checker


ACCEPTED_PUBLISH_OUTPUT = """Publishing trelis 1.0.0-dev.1 to https://pub.dev:
Package validation found the following 2 potential issues:
* Your dependency on "termunicode" should allow more than one version. For example:
* Rename the top-level "docs" directory to "doc".
Package has 2 warnings.
"""


class PublishOutputTest(unittest.TestCase):
    def validate(self, exit_code, output):
        failures = []
        warnings, notes = checker.validate_publish_output(
            exit_code, output, "1.0.0-dev.1", failures
        )
        return warnings, notes, failures

    def test_accepts_exactly_the_two_documented_warnings(self):
        warnings, notes, failures = self.validate(65, ACCEPTED_PUBLISH_OUTPUT)

        self.assertEqual(2, warnings)
        self.assertEqual([], failures)
        self.assertIn(
            "publish dry run passed with only the two documented accepted warnings",
            notes,
        )

    def test_rejects_an_unexpected_warning(self):
        output = ACCEPTED_PUBLISH_OUTPUT + "* unexpected packaging warning\n"

        _, _, failures = self.validate(65, output)

        self.assertTrue(
            any("unaccepted warnings" in failure for failure in failures),
            failures,
        )

    def test_rejects_zero_warnings_until_policy_is_updated(self):
        output = "Publishing trelis 1.0.0-dev.1 to https://pub.dev:\n"

        _, _, failures = self.validate(0, output)

        self.assertTrue(
            any("no validation warnings" in failure for failure in failures),
            failures,
        )


class GateAssessmentTest(unittest.TestCase):
    def assessment_for(self, text):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "gate.md").write_text(text, encoding="utf-8")
            with patch.object(checker, "ROOT", root):
                return checker.gate_state(Path("gate.md"))

    def test_pass_verdict_must_be_one_exact_line(self):
        split = self.assessment_for(
            "Status: resolved\n\nRelease gate verdict:\npass\n"
        )
        exact = self.assessment_for(
            "Status: resolved\n\nRelease gate verdict: pass\n"
        )

        self.assertFalse(split.passed)
        self.assertTrue(exact.passed)

    def test_waiver_scope_must_be_one_exact_line(self):
        split = self.assessment_for(
            "Status: wontfix\n\n"
            "Maintainer release waiver recorded\n"
            "Release waiver scope: stable\n1.0.0 only\n"
        )
        exact = self.assessment_for(
            "Status: wontfix\n\n"
            "Maintainer release waiver recorded\n"
            "Release waiver scope: stable 1.0.0 only\n"
        )

        self.assertFalse(split.waived)
        self.assertTrue(exact.waived)
        self.assertEqual("1.0.0", exact.waiver_scope)


class ChannelDocumentationTest(unittest.TestCase):
    DOCUMENTS = (
        "README.md",
        "docs/adaptive-theme-public-api-migration.md",
        "CHANGELOG.md",
        "lib/trelis.dart",
    )

    def write_documents(self, root, line):
        for relative in self.DOCUMENTS:
            path = root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            if relative.endswith(".dart"):
                text = f"// {line}\n"
            else:
                text = f"<!-- {line} -->\n"
            path.write_text(text, encoding="utf-8")

    def validate(self, version, stable, line):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.write_documents(root, line)
            with patch.object(checker, "ROOT", root):
                failures = []
                checker.validate_channel_documentation(version, stable, failures)
                return failures

    def test_prerelease_channel_line_is_required_in_each_document(self):
        failures = self.validate(
            "1.0.0-dev.1",
            False,
            "Release channel: prerelease 1.0.0-dev.1",
        )

        self.assertEqual([], failures)

    def test_stable_channel_line_is_required_in_each_document(self):
        failures = self.validate(
            "1.0.0",
            True,
            "Release channel: stable 1.0.0",
        )

        self.assertEqual([], failures)

    def test_stale_prerelease_channel_lines_fail_a_stable_candidate(self):
        failures = self.validate(
            "1.0.0",
            True,
            "Release channel: prerelease 1.0.0-dev.1",
        )

        self.assertTrue(
            any("release channel line" in failure for failure in failures),
            failures,
        )


if __name__ == "__main__":
    unittest.main()
