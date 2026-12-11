#!/usr/bin/env python3
"""Run with python3 scripts/test/entrypoint.py."""

# --- Contents ---
# Imports
# Environment step tests
# Test entry point

# --- Imports ---
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ENTRYPOINT = Path(__file__).parents[1] / "image" / "entrypoint.sh"
# The tests run the Bash program of the environment step here instead of in the container. It
# reads /proc/self/environ, which macOS does not have, so each test gives it a file in its place.
found = re.search(
    r"^/bin/bash -s >/etc/profile\.d/10-container-env\.sh <<'EOF'\n(.*?)^EOF$",
    ENTRYPOINT.read_text(),
    re.MULTILINE | re.DOTALL,
)
assert found is not None, "entrypoint.sh has no environment step"
STEP = found.group(1)
assert "/proc/self/environ" in STEP, (
    "the environment step does not read /proc/self/environ"
)

VALUES = {
    "EXAMPLE_PLAIN": "/home/agent/.example",
    "EXAMPLE_QUOTES": """it's "a" $HOME `id` & \\ value""",
    "EXAMPLE_LINES": "first\nexport PATH=example\nlast",
    "EXAMPLE_EMPTY": "",
}


# --- Environment step tests ---
class EnvironmentStepTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)

    def profile(self, environment):
        """Run the step on this environment, and return the path of the file that it writes."""
        environ = self.root / "environ"
        environ.write_bytes(
            b"".join(
                f"{name}={value}".encode() + b"\0"
                for name, value in environment.items()
            )
        )
        profile = self.root / "10-container-env.sh"
        result = subprocess.run(
            ["bash", "-s"],
            input=STEP.replace("/proc/self/environ", str(environ)),
            capture_output=True,
            text=True,
            check=True,
        )
        profile.write_text(result.stdout)
        return profile

    def read_back(self, profile, name, environment=None):
        """Source the file in sh with this start environment, and return the value of name."""
        result = subprocess.run(
            [
                "sh",
                "-c",
                '. "$1"; printf %s "$(printenv "$2")x"',
                "sh",
                str(profile),
                name,
            ],
            env={"PATH": os.environ["PATH"], **(environment or {})},
            capture_output=True,
            text=True,
            check=True,
        )
        # The x keeps a newline at the end of the value, which $(...) removes
        return result.stdout[:-1]

    def test_values_stay_whole(self):
        profile = self.profile(VALUES)
        for name, value in VALUES.items():
            with self.subTest(name=name):
                self.assertEqual(self.read_back(profile, name), value)

    def test_a_set_variable_keeps_its_value(self):
        profile = self.profile({"EDITOR": "nvim"})
        self.assertEqual(self.read_back(profile, "EDITOR", {"EDITOR": "vi"}), "vi")
        self.assertEqual(self.read_back(profile, "EDITOR", {"EDITOR": ""}), "")
        self.assertEqual(self.read_back(profile, "EDITOR"), "nvim")

    def test_shell_variables_and_bad_names_stay_out(self):
        profile = self.profile(
            {
                "HOME": "/root",
                "PATH": "/example",
                "USER": "root",
                "bad-name": "x",
                "KEPT": "y",
            }
        )
        self.assertEqual(
            profile.read_text().splitlines(), ["""[ "${KEPT+x}" ] || export KEPT='y'"""]
        )


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
