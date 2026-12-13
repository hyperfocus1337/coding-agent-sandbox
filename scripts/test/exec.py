#!/usr/bin/env python3
"""Run with python3 scripts/test/exec.py."""

# --- Contents ---
# Imports
# Docker, hc and caffeinate stubs
# Exit status and hangup tests
# Sandbox runtime tests
# Herdr resume tests
# Sleep prevention tests
# Container probe tests
# Test entry point

# --- Imports ---
import json
import os
import re
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from typing import ClassVar

EXEC = Path(__file__).parents[1] / "agents" / "exec.sh"
# The probe tests run probe_script here instead of in the container, with HOME in a temporary
# directory
found = re.search(
    r"^probe_script='(.*?)^true'$", EXEC.read_text(), re.MULTILINE | re.DOTALL
)
assert found is not None, "exec.sh has no probe_script"
PROBE = found.group(1)

# --- Docker, hc and caffeinate stubs ---
# Logs its arguments. The interactive client runs until a signal stops it, or exits
# with STUB_STATUS when that is set. The state probe prints the file STUB_SESSION,
# and inspect prints STUB_RUNNING.
STUB = """#!/usr/bin/env python3
import json, os, sys, time
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
if "-it" in sys.argv:
    if "STUB_STATUS" in os.environ:
        sys.exit(int(os.environ["STUB_STATUS"]))
    time.sleep(30)
elif sys.argv[1] == "inspect":
    print(os.environ.get("STUB_RUNNING", "true"))
elif "-d" not in sys.argv and "STUB_SESSION" in os.environ:
    print(open(os.environ["STUB_SESSION"]).read())
"""

# Logs its arguments, so no test writes a label into the Herdr that runs the tests
HC_STUB = """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["STUB_HC_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
"""

# Logs its pid and arguments, then holds until a signal stops it, so no test keeps the Mac
# that runs the tests awake
CAFFEINATE_STUB = """#!/usr/bin/env python3
import json, os, sys, time
with open(os.environ["STUB_CAFFEINATE_LOG"], "a") as log:
    log.write(json.dumps([os.getpid(), *sys.argv[1:]]) + "\\n")
time.sleep(60)
"""


class ExecTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        for name, text in (
            ("docker", STUB),
            ("sbx", STUB),
            ("hc", HC_STUB),
            ("caffeinate", CAFFEINATE_STUB),
        ):
            stub = Path(directory.name) / name
            stub.write_text(text)
            stub.chmod(0o755)
        self.log = Path(directory.name) / "log"
        self.hc_log = Path(directory.name) / "hc-log"
        self.caffeinate_log = Path(directory.name) / "caffeinate-log"
        self.session = Path(directory.name) / "session"
        # The tests run in Herdr too, so their terminal and any resume command are dropped
        env = {
            k: v
            for k, v in os.environ.items()
            if not k.startswith(("HC_", "AGENT_RESUME"))
        }
        self.env = {
            **env,
            "PATH": f"{directory.name}:{os.environ['PATH']}",
            "STUB_LOG": str(self.log),
            "STUB_HC_LOG": str(self.hc_log),
            "STUB_CAFFEINATE_LOG": str(self.caffeinate_log),
        }
        found = subprocess.run(
            ["bash", "-c", "command -v hc"],
            check=False,
            env=self.env,
            capture_output=True,
            text=True,
        )
        assert found.stdout.strip() == str(Path(directory.name) / "hc"), (
            "hc stub not first on PATH"
        )

    def calls(self, log=None):
        log = log or self.log
        return (
            [json.loads(line) for line in log.read_text().splitlines()]
            if log.exists()
            else []
        )

    def hc_calls(self):
        return self.calls(self.hc_log)

    def wait_for(self, check, timeout=10):
        end = time.monotonic() + timeout
        while not check():
            self.assertLess(time.monotonic(), end, "timed out")
            time.sleep(0.05)

    def start(self, **env):
        return subprocess.Popen(
            ["bash", str(EXEC), "sandbox", "cd p; claude", "-e", "EXTRA=1"],
            stdin=subprocess.DEVNULL,
            env={**self.env, **env},
        )

    # --- Exit status and hangup tests ---
    def test_passes_exit_status_and_options(self):
        self.assertEqual(self.start(STUB_STATUS="7").wait(timeout=10), 7)
        [call] = self.calls()
        self.assertEqual(
            call[:8],
            ["exec", "-it", "-u", "agent", "-e", "TERM_PROGRAM", "-e", "COLORTERM"],
        )
        self.assertRegex(call[9], r"^AGENT_EXEC_ID=[0-9A-Fa-f-]{36}$")
        self.assertEqual(
            call[10:], ["-e", "EXTRA=1", "sandbox", "fish", "-C", "cd p; claude"]
        )

    def test_hangup_stops_the_marked_session(self):
        wrapper = self.start()
        while not self.calls():
            time.sleep(0.05)
        started = time.monotonic()
        wrapper.send_signal(signal.SIGHUP)
        self.assertEqual(wrapper.wait(timeout=10), 129)
        self.assertLess(time.monotonic() - started, 5)
        launch, stop = self.calls()
        self.assertEqual(stop[:6], ["exec", "-d", "-u", "agent", "sandbox", "sh"])
        self.assertEqual(stop[6], "-c")
        self.assertIn("kill -HUP", stop[7])
        self.assertEqual(stop[8:], ["sh", launch[9].removeprefix("AGENT_EXEC_ID=")])

    # --- Sandbox runtime tests ---
    def test_sbx_runtime_starts_the_program_in_the_folder_and_stops_it_at_a_hangup(
        self,
    ):
        wrapper = subprocess.Popen(
            ["bash", str(EXEC), "example", "/data/example", "claude", "--continue"],
            stdin=subprocess.DEVNULL,
            env={
                **self.env,
                "AGENT_RUNTIME": "sbx",
                "COLORTERM": "truecolor",
                "TERM_PROGRAM": "ghostty",
            },
        )
        self.wait_for(lambda: self.calls())
        wrapper.send_signal(signal.SIGHUP)
        self.assertEqual(wrapper.wait(timeout=10), 129)
        # sbx exec has no -d, so the stop goes on after the wrapper is gone
        self.wait_for(lambda: len(self.calls()) == 2)
        launch, stop = self.calls()
        self.assertEqual(
            launch[:6],
            ["exec", "-it", "-e", "COLORTERM=truecolor", "-e", "TERM_PROGRAM=ghostty"],
        )
        self.assertRegex(launch[7], r"^AGENT_EXEC_ID=[0-9A-Fa-f-]{36}$")
        self.assertEqual(
            launch[8:], ["-w", "/data/example", "example", "claude", "--continue"]
        )
        self.assertEqual(stop[:4], ["exec", "example", "sh", "-c"])
        self.assertIn("kill -HUP", stop[4])
        self.assertEqual(stop[5:], ["sh", launch[7].removeprefix("AGENT_EXEC_ID=")])

    # --- Herdr resume tests ---
    HERDR: ClassVar[dict[str, str]] = {
        "HC_TERMINAL_ID": "t7",
        "AGENT_RESUME": "cas resume claude p",
        "AGENT_RESUME_ID": "cas resume claude {} p",
    }
    UUID = "0e015fb1-3d05-45bd-b882-51b4b4d120d7"
    LABEL = "coding-agent-sandbox.resume="

    def labels(self):
        return [call[2].removeprefix(self.LABEL) for call in self.hc_calls()]

    def test_herdr_labels_the_launch_command_then_the_saved_session(self):
        # A container that names anything but a UUID gets nothing into the host command
        self.session.write_text("idle\nx; touch /tmp/pwned")
        wrapper = self.start(**self.HERDR, STUB_SESSION=str(self.session))
        self.wait_for(
            lambda: any("-c" in call and "-d" not in call for call in self.calls())
        )
        self.assertEqual(
            self.hc_calls(), [["label", "t7", self.LABEL + "cas resume claude p"]]
        )
        self.session.write_text(f"idle\n{self.UUID}")
        self.wait_for(lambda: len(self.labels()) == 2)
        self.assertEqual(self.labels()[1], f"cas resume claude {self.UUID} p")
        # The probe has the options of the session, but not its mark, which stop() kills
        probe = next(call for call in self.calls() if "-c" in call and "-d" not in call)
        self.assertEqual(probe[:5], ["exec", "-u", "agent", "-e", "EXTRA=1"])
        self.assertFalse(any(arg.startswith("AGENT_EXEC_ID=") for arg in probe))
        # A hangup is a closed tab: the label stays for reopen-tab
        wrapper.send_signal(signal.SIGHUP)
        self.assertEqual(wrapper.wait(timeout=10), 129)
        time.sleep(0.3)
        self.assertNotIn("", self.labels())

    def test_herdr_ended_session_removes_its_label(self):
        self.assertEqual(self.start(**self.HERDR, STUB_STATUS="0").wait(timeout=10), 0)
        self.assertEqual(self.hc_calls()[-1], ["label", "t7", self.LABEL])

    def test_herdr_stopped_container_keeps_the_label(self):
        status = self.start(**self.HERDR, STUB_STATUS="1", STUB_RUNNING="false")
        self.assertEqual(status.wait(timeout=10), 1)
        self.assertEqual(self.labels(), ["cas resume claude p"])

    def test_herdr_new_session_drops_an_earlier_label(self):
        env = {k: v for k, v in self.HERDR.items() if k != "AGENT_RESUME"}
        wrapper = self.start(**env)
        self.wait_for(lambda: self.hc_calls())
        self.assertEqual(self.hc_calls()[0], ["label", "t7", self.LABEL])
        wrapper.send_signal(signal.SIGHUP)
        self.assertEqual(wrapper.wait(timeout=10), 129)

    def test_outside_herdr_keeps_nothing(self):
        env = {k: v for k, v in self.HERDR.items() if k != "HC_TERMINAL_ID"}
        self.assertEqual(self.start(**env, STUB_STATUS="0").wait(timeout=10), 0)
        self.assertEqual(self.hc_calls(), [])

    def caffeinates(self):
        return self.calls(self.caffeinate_log)

    def gone(self, pid):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        # A zombie still answers kill 0 until its parent reaps it
        return Path(f"/proc/{pid}/stat").read_text().split()[2] == "Z"

    # --- Sleep prevention tests ---
    def test_holds_the_mac_awake_while_the_agent_works(self):
        self.session.write_text("working\n")
        wrapper = self.start(STUB_SESSION=str(self.session))
        self.wait_for(lambda: self.caffeinates())
        [[pid, *args]] = self.caffeinates()
        # -w ties the hold to exec.sh, so a SIGKILL of exec.sh ends it too
        self.assertEqual(args, ["-i", "-w", str(wrapper.pid)])
        self.session.write_text("idle\n")
        self.wait_for(lambda: self.gone(pid))
        self.session.write_text("working\n")
        self.wait_for(lambda: len(self.caffeinates()) == 2)
        pid = self.caffeinates()[1][0]
        # A hangup lets the Mac sleep again
        wrapper.send_signal(signal.SIGHUP)
        self.assertEqual(wrapper.wait(timeout=10), 129)
        self.wait_for(lambda: self.gone(pid))
        self.assertEqual(self.hc_calls(), [])

    # --- Container probe tests ---

    def probe(self, home, mark):
        return subprocess.run(
            ["sh", "-c", PROBE + "true", "sh", mark],
            env={**self.env, "HOME": str(home)},
            capture_output=True,
            text=True,
            check=True,
        ).stdout.splitlines()

    def test_probe_reads_claude_status_and_saved_session(self):
        home = Path(tempfile.mkdtemp())
        self.addCleanup(subprocess.run, ["rm", "-rf", str(home)], check=False)
        mark = f"probe-{os.getpid()}-claude"
        agent = subprocess.Popen(
            ["sleep", "30"], env={**self.env, "AGENT_EXEC_ID": mark}
        )
        self.addCleanup(agent.wait)
        self.addCleanup(agent.kill)
        sessions = home / ".claude" / "sessions"
        sessions.mkdir(parents=True)
        status = sessions / f"{agent.pid}.json"
        record = {"kind": "interactive", "sessionId": self.UUID, "status": "busy"}
        status.write_text(json.dumps(record, separators=(",", ":")))
        # No user message yet: nothing to resume
        self.assertEqual(self.probe(home, mark), ["working", ""])
        transcript = home / ".claude" / "projects" / "p" / f"{self.UUID}.jsonl"
        transcript.parent.mkdir(parents=True)
        transcript.write_text('{"message":{"role":"user"}}\n')
        self.assertEqual(self.probe(home, mark), ["working", self.UUID])
        record["status"] = "idle"
        status.write_text(json.dumps(record, separators=(",", ":")))
        self.assertEqual(self.probe(home, mark), ["idle", self.UUID])

    def test_probe_reads_the_state_files_of_pi_and_codex(self):
        home = Path(tempfile.mkdtemp())
        self.addCleanup(subprocess.run, ["rm", "-rf", str(home)], check=False)
        mark = f"probe-{os.getpid()}-files"
        state = Path("/tmp/agent-state")
        state.mkdir(exist_ok=True)
        for suffix in ".state", ".session":
            self.addCleanup((state / (mark + suffix)).unlink, missing_ok=True)
        self.assertEqual(self.probe(home, mark), ["idle", ""])
        (state / f"{mark}.state").write_text("working\n")
        (state / f"{mark}.session").write_text(self.UUID + "\n")
        # A session id with no saved transcript is not kept
        self.assertEqual(self.probe(home, mark), ["working", ""])
        for saved in (
            home
            / ".pi/agent/sessions/--p--"
            / f"2026-01-01T00-00-00-000Z_{self.UUID}.jsonl",
            home
            / ".codex/sessions/2026/01/01"
            / f"rollout-2026-01-01T00-00-00-{self.UUID}.jsonl",
        ):
            with self.subTest(saved=saved.name):
                saved.parent.mkdir(parents=True)
                saved.touch()
                self.assertEqual(self.probe(home, mark), ["working", self.UUID])
                saved.unlink()
        (state / f"{mark}.state").write_text("idle\n")
        self.assertEqual(self.probe(home, mark), ["idle", ""])


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
