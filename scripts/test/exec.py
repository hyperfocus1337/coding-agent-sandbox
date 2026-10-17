#!/usr/bin/env python3
"""Run with python3 scripts/test/exec.py."""

# --- Contents ---
# Imports
# Docker stub
# Exit status and hangup tests
# Test entry point

# --- Imports ---
import json
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

EXEC = Path(__file__).parents[1] / "agents" / "exec.sh"

# --- Docker stub ---
# Logs its arguments. The interactive client runs until a signal stops it, or exits
# with STUB_STATUS when that is set.
STUB = """#!/usr/bin/env python3
import json, os, sys, time
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
if "-it" in sys.argv:
    if "STUB_STATUS" in os.environ:
        sys.exit(int(os.environ["STUB_STATUS"]))
    time.sleep(30)
"""


class ExecTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        stub = Path(directory.name) / "docker"
        stub.write_text(STUB)
        stub.chmod(0o755)
        self.log = Path(directory.name) / "log"
        self.env = {**os.environ, "PATH": f"{directory.name}:{os.environ['PATH']}", "STUB_LOG": str(self.log)}

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def start(self, **env):
        return subprocess.Popen(["bash", str(EXEC), "sandbox", "cd p; claude", "-e", "EXTRA=1"],
                                stdin=subprocess.DEVNULL, env={**self.env, **env})

    # --- Exit status and hangup tests ---
    def test_passes_exit_status_and_options(self):
        self.assertEqual(self.start(STUB_STATUS="7").wait(timeout=10), 7)
        [call] = self.calls()
        self.assertEqual(call[:8], ["exec", "-it", "-u", "user", "-e", "TERM_PROGRAM", "-e", "COLORTERM"])
        self.assertRegex(call[9], r"^AGENT_EXEC_ID=[0-9A-Fa-f-]{36}$")
        self.assertEqual(call[10:], ["-e", "EXTRA=1", "sandbox", "fish", "-C", "cd p; claude"])

    def test_hangup_stops_the_marked_session(self):
        wrapper = self.start()
        while not self.calls():
            time.sleep(0.05)
        started = time.monotonic()
        wrapper.send_signal(signal.SIGHUP)
        self.assertEqual(wrapper.wait(timeout=10), 129)
        self.assertLess(time.monotonic() - started, 5)
        launch, stop = self.calls()
        self.assertEqual(stop[:6], ["exec", "-d", "-u", "user", "sandbox", "sh"])
        self.assertEqual(stop[6], "-c")
        self.assertIn("kill -HUP", stop[7])
        self.assertEqual(stop[8:], ["sh", launch[9].removeprefix("AGENT_EXEC_ID=")])


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
