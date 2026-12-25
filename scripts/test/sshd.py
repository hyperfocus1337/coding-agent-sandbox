#!/usr/bin/env python3
"""Run with python3 scripts/test/sshd.py."""

# --- Contents ---
# Imports
# sbx stub
# Connection tests
# Test entry point

# --- Imports ---
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SSHD = Path(__file__).parents[1] / "sbx" / "run" / "sshd.sh"

# --- sbx stub ---
# Logs its arguments, and answers `ls` with one sandbox in the state STUB_STATUS
SBX_STUB = """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
if sys.argv[1] == "ls":
    print(json.dumps([{"name": "example", "status": os.environ["STUB_STATUS"]}]))
"""


# --- Connection tests ---
class ConnectionTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        stub = Path(directory.name) / "sbx"
        stub.write_text(SBX_STUB)
        stub.chmod(0o755)
        self.log = Path(directory.name) / "log"
        self.path = f"{directory.name}:{os.environ['PATH']}"

    def connect(self, command=None, status="running"):
        env = {
            **os.environ,
            "PATH": self.path,
            "STUB_LOG": str(self.log),
            "STUB_STATUS": status,
        }
        env.pop("SSH_ORIGINAL_COMMAND", None)
        if command is not None:
            env["SSH_ORIGINAL_COMMAND"] = command
        return subprocess.run(
            ["/bin/bash", str(SSHD), "example", "--forced"],
            env=env,
            capture_output=True,
            text=True,
        )

    def execs(self):
        if not self.log.exists():
            return []
        calls = [json.loads(line) for line in self.log.read_text().splitlines()]
        return [call for call in calls if call[0] == "exec"]

    def test_runs_the_command_in_the_sandbox_only(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = Path(directory) / "marker"
            command = f"touch '{marker}'; echo $(id)"
            self.assertEqual(self.connect(command).returncode, 0)
            self.assertEqual(
                self.execs(), [["exec", "-i", "example", "sh", "-c", command]]
            )
            # The stub runs nothing, so a marker means that the command ran on the Mac
            self.assertFalse(marker.exists())

    def test_refuses_a_login_without_a_command(self):
        self.assertEqual(self.connect().returncode, 1)
        self.assertEqual(self.execs(), [])

    def test_does_not_start_a_stopped_sandbox(self):
        self.assertEqual(self.connect("hc connect", "stopped").returncode, 1)
        self.assertEqual(self.execs(), [])


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
