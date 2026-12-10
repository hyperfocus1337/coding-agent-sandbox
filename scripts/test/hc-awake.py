#!/usr/bin/env python3
"""Run with python3 scripts/test/hc-awake.py."""

# --- Contents ---
# Imports
# hc, pgrep and caffeinate stubs
# Sleep prevention tests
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

AWAKE = Path(__file__).parents[1] / "agents" / "hc-awake.sh"

# --- hc, pgrep and caffeinate stubs ---
# Logs the call, then prints the file STUB_HC_LS as the answer of `hc ls --json`, or fails when
# there is none
HC_STUB = """#!/usr/bin/env python3
import os, sys
open(os.environ["STUB_HC_LOG"], "a").write("call\\n")
try:
    print(open(os.environ["STUB_HC_LS"]).read())
except OSError:
    sys.exit(1)
"""

# Finds a core process, unless the file STUB_NO_CORE is there
PGREP_STUB = """#!/usr/bin/env python3
import os, sys
sys.exit(os.path.exists(os.environ["STUB_NO_CORE"]))
"""

# Logs its pid and arguments, then holds until a signal stops it, so no test keeps the Mac
# that runs the tests awake
CAFFEINATE_STUB = """#!/usr/bin/env python3
import json, os, sys, time
with open(os.environ["STUB_CAFFEINATE_LOG"], "a") as log:
    log.write(json.dumps([os.getpid(), *sys.argv[1:]]) + "\\n")
time.sleep(60)
"""


def terminals(*pairs):
    """The answer of hc ls --json for terminals given as (address, status)."""
    return json.dumps(
        {"terminals": [{"address": a, "status": s, "state": "live"} for a, s in pairs]}
    )


# --- Sleep prevention tests ---
class AwakeTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        for name, text in (
            ("hc", HC_STUB),
            ("pgrep", PGREP_STUB),
            ("caffeinate", CAFFEINATE_STUB),
        ):
            stub = Path(directory.name) / name
            stub.write_text(text)
            stub.chmod(0o755)
        self.ls = Path(directory.name) / "ls"
        self.log = Path(directory.name) / "caffeinate-log"
        self.hc_log = Path(directory.name) / "hc-log"
        self.no_core = Path(directory.name) / "no-core"
        self.env = {
            **os.environ,
            "PATH": f"{directory.name}:{os.environ['PATH']}",
            "STUB_HC_LS": str(self.ls),
            "STUB_CAFFEINATE_LOG": str(self.log),
            "STUB_HC_LOG": str(self.hc_log),
            "STUB_NO_CORE": str(self.no_core),
        }

    def start(self):
        # launchd runs the script with /bin/bash, which is Bash 3.2 on macOS
        watcher = subprocess.Popen(
            ["/bin/bash", str(AWAKE)], stdin=subprocess.DEVNULL, env=self.env
        )
        # SIGTERM, so the watcher also stops its caffeinate when a test fails
        self.addCleanup(watcher.wait)
        self.addCleanup(watcher.terminate)
        return watcher

    def caffeinates(self):
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def wait_for(self, check, timeout=15):
        end = time.monotonic() + timeout
        while not check():
            self.assertLess(time.monotonic(), end, "timed out")
            time.sleep(0.05)

    def gone(self, pid):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        return False

    def test_holds_the_mac_awake_while_a_machine_terminal_works(self):
        self.ls.write_text(terminals(("t1", "idle"), ("sandbox/t7", "working")))
        watcher = self.start()
        self.wait_for(lambda: self.caffeinates())
        [[pid, *args]] = self.caffeinates()
        # -w ties the hold to the watcher, so a SIGKILL of the watcher ends it too
        self.assertEqual(args, ["-i", "-w", str(watcher.pid)])
        self.ls.write_text(terminals(("sandbox/t7", "done")))
        self.wait_for(lambda: self.gone(pid))
        self.ls.write_text(terminals(("sandbox/t7", "working")))
        self.wait_for(lambda: len(self.caffeinates()) == 2)
        pid = self.caffeinates()[1][0]
        # A stopped watcher lets the Mac sleep again
        watcher.send_signal(signal.SIGTERM)
        self.assertEqual(watcher.wait(timeout=10), 0)
        self.wait_for(lambda: self.gone(pid))

    def test_other_terminals_hold_nothing(self):
        # A host terminal, a terminal of another machine, a blocked one, one without an address
        self.ls.write_text(
            terminals(
                ("t1", "working"),
                ("vps/t2", "working"),
                ("sandbox/t3", "blocked"),
                (None, "working"),
            )
        )
        self.start()
        time.sleep(7)
        self.assertEqual(self.caffeinates(), [])

    def test_a_terminal_without_an_address_hides_no_other(self):
        self.ls.write_text(terminals((None, "idle"), ("sandbox/t7", "working")))
        self.start()
        self.wait_for(lambda: self.caffeinates())

    def test_a_failed_hc_lets_the_mac_sleep(self):
        self.ls.write_text(terminals(("sandbox/t7", "working")))
        self.start()
        self.wait_for(lambda: self.caffeinates())
        [[pid, *_]] = self.caffeinates()
        self.ls.unlink()
        self.wait_for(lambda: self.gone(pid))
        # The watcher still polls, and holds again when hc answers
        self.ls.write_text(terminals(("sandbox/t7", "working")))
        self.wait_for(lambda: len(self.caffeinates()) == 2)

    def test_a_stopped_core_is_not_started(self):
        self.no_core.write_text("")
        self.ls.write_text(terminals(("sandbox/t7", "working")))
        self.start()
        time.sleep(7)
        self.assertFalse(self.hc_log.exists())
        self.assertEqual(self.caffeinates(), [])


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
