#!/usr/bin/env python3
"""Run with python3 scripts/test/retry.py."""

# --- Contents ---
# Imports
# Retry tests
# Test entry point

# --- Imports ---
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

RETRY = Path(__file__).parents[1] / "image" / "retry.sh"

# Fails with status 7 until call number PASS_AT, and counts its calls in the file COUNT.
FLAKY = """#!/bin/sh
count=$(($(cat "$COUNT" 2>/dev/null || echo 0) + 1))
echo "$count" >"$COUNT"
[ "$count" -ge "$PASS_AT" ] || exit 7
"""
# In place of the real sleep, so a test does not wait: it writes its argument to the file SLEEPS.
SLEEP = """#!/bin/sh
echo "$1" >>"$SLEEPS"
"""


# --- Retry tests ---
class RetryTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        for name, text in (("flaky", FLAKY), ("sleep", SLEEP)):
            stub = self.root / name
            stub.write_text(text)
            stub.chmod(0o755)

    def retry(self, pass_at):
        """Run retry on a command that passes at call pass_at: the status, the calls, the sleeps."""
        result = subprocess.run(
            ["sh", str(RETRY), "flaky"],
            env={
                "PATH": f"{self.root}:{os.environ['PATH']}",
                "COUNT": str(self.root / "count"),
                "SLEEPS": str(self.root / "sleeps"),
                "PASS_AT": str(pass_at),
            },
            capture_output=True,
            text=True,
            check=False,
        )
        sleeps = self.root / "sleeps"
        return (
            result.returncode,
            int((self.root / "count").read_text()),
            sleeps.read_text().split() if sleeps.exists() else [],
        )

    def test_a_command_that_passes_runs_one_time(self):
        self.assertEqual(self.retry(1), (0, 1, []))

    def test_a_command_that_passes_at_the_third_call_gets_two_waits(self):
        self.assertEqual(self.retry(3), (0, 3, ["30", "30"]))

    def test_a_command_that_always_fails_stops_at_five_calls_with_its_status(self):
        self.assertEqual(self.retry(99), (7, 5, ["30"] * 4))


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
