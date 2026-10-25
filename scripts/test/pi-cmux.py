#!/usr/bin/env python3
"""Run with python3 scripts/test/pi-cmux.py."""

# --- Contents ---
# Imports
# Bridge and environment fixtures
# Target validation
# Socket protocol
# Docker passthrough
# Lifecycle test helper
# Lifecycle and cleanup tests
# Test entry point

# --- Imports ---
import importlib.util
import io
import os
import socket
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

# --- Bridge and environment fixtures ---
spec = importlib.util.spec_from_file_location(
    "pi_cmux", Path(__file__).parents[1] / "agents" / "pi-cmux.py"
)
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)
WORKSPACE = "11111111-1111-4111-8111-111111111111"
SURFACE = "22222222-2222-4222-8222-222222222222"
ENV = {
    "CMUX_WORKSPACE_ID": WORKSPACE,
    "CMUX_SURFACE_ID": SURFACE,
    "CMUX_SOCKET_PATH": "/tmp/cmux-test.sock",
}


class BridgeTests(unittest.TestCase):
    # --- Target validation ---
    def test_target_and_validation(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertIsNone(bridge.target())
        with patch.dict(os.environ, ENV, clear=True):
            self.assertEqual(
                bridge.target(), (ENV["CMUX_SOCKET_PATH"], WORKSPACE, SURFACE)
            )
        with (
            patch.dict(
                os.environ, {**ENV, "CMUX_SURFACE_ID": "x\nclear_status pi"}, clear=True
            ),
            self.assertRaises(ValueError),
        ):
            bridge.target()

    # --- Socket protocol ---
    def test_real_socket_protocol(self):
        with tempfile.TemporaryDirectory() as directory:
            path = str(Path(directory) / "cmux.sock")
            commands = []
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
                server.bind(path)
                server.listen()
                server.settimeout(5)

                def receive():
                    for _ in range(3):
                        client, _ = server.accept()
                        with client, client.makefile("rb") as reader:
                            for _ in range(3):
                                commands.append(reader.readline().decode().strip())
                                client.sendall(b"OK\n")

                thread = threading.Thread(target=receive)
                thread.start()
                with patch.dict(
                    os.environ, {"CMUX_SOCKET_PASSWORD": "test-secret"}, clear=True
                ):
                    for state in ("running", "idle", "closed"):
                        bridge.publish((path, WORKSPACE, SURFACE), state)
                thread.join(timeout=5)
                self.assertFalse(thread.is_alive())
            scope = f"--tab={WORKSPACE} --panel={SURFACE}"
            self.assertEqual(
                commands,
                [
                    "auth test-secret",
                    f"set_agent_lifecycle pi running {scope}",
                    f"set_status pi_sandbox running --icon=bolt.fill {scope}",
                    "auth test-secret",
                    f"set_agent_lifecycle pi idle {scope}",
                    f"set_status pi_sandbox idle --icon=pause.circle.fill {scope}",
                    "auth test-secret",
                    f"set_agent_lifecycle pi unknown {scope}",
                    f"clear_status pi_sandbox {scope}",
                ],
            )

    # --- Docker passthrough ---
    def test_outside_cmux_passthrough(self):
        with (
            patch.dict(os.environ, {}, clear=True),
            patch.object(bridge.os, "execvp", return_value=7) as call,
        ):
            self.assertEqual(bridge.run("sandbox", "pi --continue"), 7)
        self.assertEqual(call.call_args.args[0], "bash")
        self.assertEqual(
            call.call_args.args[1], ["bash", bridge.EXEC, "sandbox", "pi --continue"]
        )

    # --- Lifecycle test helper ---
    def exercise_run(self, events, fail_launch=False):
        child = Mock()
        child.poll.side_effect = [None] * len(events) + [7, 7]
        child.wait.return_value = 7
        directory = "/tmp/cmux-pi.A123456789"
        reads = [subprocess.CompletedProcess([], 0, event, b"") for event in events]
        reads.append(subprocess.CompletedProcess([], 0, b"", b""))  # rm on exit
        with (
            patch.dict(os.environ, ENV, clear=True),
            patch.object(
                bridge.subprocess, "check_output", return_value=directory + "\n"
            ),
            patch.object(
                bridge.subprocess,
                "Popen",
                side_effect=OSError("launch failed") if fail_launch else None,
                return_value=child,
            ) as launch,
            patch.object(bridge.subprocess, "run", side_effect=reads) as run,
            patch.object(bridge, "publish") as publish,
            patch.object(bridge.time, "sleep"),
        ):
            if fail_launch:
                with self.assertRaises(OSError):
                    bridge.run("sandbox", "pi")
            else:
                self.assertEqual(bridge.run("sandbox", "pi"), 7)
        self.assertIn(f"CMUX_PI_STATE_FILE={directory}/state", launch.call_args.args[0])
        self.assertNotIn("CMUX_SOCKET_PATH", " ".join(launch.call_args.args[0]))
        self.assertEqual(run.call_args.args[0][-4:], ["rm", "-rf", "--", directory])
        return [call.args[1] for call in publish.call_args_list]

    # --- Lifecycle and cleanup tests ---
    def test_transitions_ignore_unknown_and_duplicate_states(self):
        self.assertEqual(
            self.exercise_run(
                [
                    b"idle\n",
                    b"running\n",
                    b"running\n",
                    b"set_status evil\n",
                    b"idle\n",
                    b"closed\n",
                ]
            ),
            ["idle", "running", "idle", "closed", "closed"],
        )

    def test_cleanup_after_launch_failure(self):
        self.assertEqual(self.exercise_run([], fail_launch=True), ["closed"])

    def test_retry_after_transport_failure(self):
        child = Mock()
        child.poll.side_effect = [None, None, 0, 0]
        child.wait.return_value = 0
        result = subprocess.CompletedProcess([], 0, b"running\n", b"")
        with (
            patch.dict(os.environ, ENV, clear=True),
            patch.object(
                bridge.subprocess,
                "check_output",
                return_value="/tmp/cmux-pi.A123456789",
            ),
            patch.object(bridge.subprocess, "Popen", return_value=child),
            patch.object(bridge.subprocess, "run", return_value=result),
            patch.object(
                bridge,
                "publish",
                side_effect=[OSError("socket unavailable"), None, None],
            ) as publish,
            patch.object(bridge.time, "sleep"),
            patch("sys.stderr"),
        ):
            self.assertEqual(bridge.run("sandbox", "pi"), 0)
        self.assertEqual(
            [call.args[1] for call in publish.call_args_list],
            ["running", "running", "closed"],
        )

    def test_bridge_warnings_wait_for_exit_and_clear_on_recovery(self):
        idle = subprocess.CompletedProcess([], 0, b"idle\n", b"")
        missing = subprocess.CompletedProcess([], 1, b"", b"No such file")
        for failure in (
            subprocess.TimeoutExpired(["docker", "exec"], 3),
            OSError("socket unavailable"),
            missing,
        ):
            for recover in (False, True):
                with self.subTest(failure=failure, recover=recover):
                    child = Mock()
                    reads = [idle, failure] + ([idle] if recover else [])
                    child.poll.side_effect = [None] * len(reads) + [0, 0]
                    stderr = io.StringIO()

                    def wait(stderr=stderr):
                        self.assertEqual(stderr.getvalue(), "")
                        return 0

                    child.wait.side_effect = wait
                    with (
                        patch.dict(os.environ, ENV, clear=True),
                        patch.object(
                            bridge.subprocess,
                            "check_output",
                            return_value="/tmp/cmux-pi.A123456789",
                        ),
                        patch.object(bridge.subprocess, "Popen", return_value=child),
                        patch.object(
                            bridge.subprocess, "run", side_effect=reads + [idle]
                        ),
                        patch.object(bridge, "publish"),
                        patch.object(
                            bridge.time, "monotonic", side_effect=[0] + [6] * len(reads)
                        ),
                        patch.object(
                            bridge.time,
                            "sleep",
                            side_effect=lambda _, stderr=stderr: self.assertEqual(
                                stderr.getvalue(), ""
                            ),
                        ),
                        patch("sys.stderr", stderr),
                    ):
                        self.assertEqual(bridge.run("sandbox", "pi"), 0)
                    if recover:
                        self.assertEqual(stderr.getvalue(), "")
                    else:
                        self.assertIn(
                            "State bridge did not recover:", stderr.getvalue()
                        )
                        self.assertNotIn("Command '[", stderr.getvalue())

    def test_cleanup_on_launcher_termination(self):
        child = Mock()
        child.poll.return_value = None
        child.wait.return_value = 143
        result = subprocess.CompletedProcess([], 0, b"running\n", b"")
        with (
            patch.dict(os.environ, ENV, clear=True),
            patch.object(
                bridge.subprocess,
                "check_output",
                return_value="/tmp/cmux-pi.A123456789",
            ),
            patch.object(bridge.subprocess, "Popen", return_value=child),
            patch.object(bridge.subprocess, "run", return_value=result) as run,
            patch.object(bridge, "publish") as publish,
            patch.object(bridge.time, "sleep", side_effect=SystemExit(143)),
            self.assertRaises(SystemExit),
        ):
            bridge.run("sandbox", "pi")
        child.terminate.assert_called_once()
        self.assertEqual(publish.call_args.args[1], "closed")
        self.assertEqual(
            run.call_args.args[0][-4:], ["rm", "-rf", "--", "/tmp/cmux-pi.A123456789"]
        )

    def test_reject_unsafe_cleanup_path(self):
        with (
            patch.dict(os.environ, ENV, clear=True),
            patch.object(
                bridge.subprocess,
                "check_output",
                return_value="/tmp/cmux-pi.x/../../home/user",
            ),
            patch.object(bridge.subprocess, "Popen") as launch,
        ):
            with self.assertRaises(ValueError):
                bridge.run("sandbox", "pi")
            launch.assert_not_called()


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
