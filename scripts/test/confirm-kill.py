#!/usr/bin/env python3
"""Run with python3 scripts/test/confirm-kill.py."""

# --- Contents ---
# Imports
# Docker stub
# Guard tests
# Test entry point

# --- Imports ---
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

GUARD = Path(__file__).parents[1] / "container" / "confirm-kill.sh"

# --- Docker stub ---
# Logs its arguments and answers the three questions the guard asks: is the container
# running, which config hash it was built from (and which compose wants now), and what
# the fish processes of the marked sessions run.
STUB = """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
args = sys.argv[1:]
if args[0] == "inspect":
    print(os.environ["STUB_BUILT"] if "config-hash" in args[2] else os.environ["STUB_RUNNING"])
elif args[0] == "compose":
    print("sandbox " + os.environ["STUB_WANTED"])
elif args[0] == "exec":
    sys.stdout.write(os.environ["STUB_PS"])
"""

PI = "fish -C cd coding-agent-config; pi --approve --extension (begin; string replace -rf x) \n"
CLAUDE = "fish -C cd chezmoi; claude --dangerously-skip-permissions \n"


class GuardTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        stub = Path(directory.name) / "docker"
        stub.write_text(STUB)
        stub.chmod(0o755)
        self.log = Path(directory.name) / "log"
        self.env = {
            **os.environ,
            "PATH": f"{directory.name}:{os.environ['PATH']}",
            "STUB_LOG": str(self.log),
            "STUB_RUNNING": "true",
            "STUB_BUILT": "a",
            "STUB_WANTED": "a",
            "STUB_PS": PI + CLAUDE,
        }
        self.env.pop("SANDBOX_CONFIRMED", None)

    def calls(self):
        return (
            [json.loads(line) for line in self.log.read_text().splitlines()]
            if self.log.exists()
            else []
        )

    def run_guard(self, *args, answer="", **env):
        return subprocess.run(
            ["bash", str(GUARD), "sandbox", *args],
            check=False,
            input=answer,
            capture_output=True,
            text=True,
            env={**self.env, **env},
        )

    # --- Guard tests ---
    def test_lists_sessions_and_stops_on_no(self):
        result = self.run_guard(answer="n\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("  coding-agent-config: pi\n  chezmoi: claude\n", result.stderr)
        self.assertEqual(self.calls()[-1][:4], ["exec", "-u", "agent", "sandbox"])

    def test_yes_lets_the_kill_go_on(self):
        self.assertEqual(self.run_guard(answer="y\n").returncode, 0)

    def test_no_terminal_answer_stops(self):
        self.assertEqual(self.run_guard().returncode, 1)

    def test_list_prints_without_asking(self):
        result = self.run_guard("--list")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(
            result.stdout, "  coding-agent-config: pi\n  chezmoi: claude\n"
        )
        self.assertEqual(self.run_guard("--list", STUB_PS="").stdout, "")

    def test_silent_without_sessions(self):
        result = self.run_guard(STUB_PS="")
        self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_silent_when_not_running(self):
        self.assertEqual(self.run_guard(STUB_RUNNING="false").returncode, 0)
        self.assertEqual(len(self.calls()), 1)

    def test_confirmed_caller_skips_docker(self):
        self.assertEqual(self.run_guard(SANDBOX_CONFIRMED="1").returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_compose_mode_skips_unchanged_config(self):
        self.assertEqual(self.run_guard("-f", "c.yml").returncode, 0)
        self.assertEqual(
            self.calls()[-1], ["compose", "-f", "c.yml", "config", "--hash", "sandbox"]
        )

    def test_compose_mode_asks_on_changed_config(self):
        self.assertEqual(
            self.run_guard("-f", "c.yml", answer="n\n", STUB_WANTED="b").returncode, 1
        )


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
