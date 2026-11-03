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
# Sleep prevention tests
# Test entry point

# --- Imports ---
import importlib.util
import io
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

# --- Bridge and environment fixtures ---
spec = importlib.util.spec_from_file_location(
    "pi_cmux", Path(__file__).parents[1] / "cmux" / "pi-cmux.py"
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
    def setUp(self):
        # Lifecycle tests do not need the optional background naming channel.
        self.naming_worker = bridge.naming_worker
        worker = patch.object(bridge, "naming_worker")
        worker.start()
        self.addCleanup(worker.stop)
        # Lifecycle tests share one Popen mock with Pi, so they must not start caffeinate.
        self.hold_awake = bridge.hold_awake
        hold = patch.object(bridge, "hold_awake")
        self.hold = hold.start()
        self.addCleanup(hold.stop)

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

    def test_naming_rpc_socket_protocol(self):
        with tempfile.TemporaryDirectory() as directory:
            path = str(Path(directory) / "cmux.sock")
            received = []
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
                server.bind(path)
                server.listen()
                server.settimeout(5)

                def receive():
                    client, _ = server.accept()
                    with client, client.makefile("rb") as reader:
                        received.append(reader.readline().decode().strip())
                        client.sendall(b"OK\n")
                        request = json.loads(reader.readline())
                        received.append(request)
                        client.sendall(
                            (
                                json.dumps(
                                    {
                                        "id": request["id"],
                                        "ok": True,
                                        "result": {"enabled": True},
                                    }
                                )
                                + "\n"
                            ).encode()
                        )

                thread = threading.Thread(target=receive)
                thread.start()
                with patch.dict(
                    os.environ, {"CMUX_SOCKET_PASSWORD": "test-secret"}, clear=True
                ):
                    self.assertEqual(
                        bridge.naming_rpc((path, WORKSPACE, SURFACE), {"probe": True}),
                        {"enabled": True},
                    )
                thread.join(timeout=5)
                self.assertFalse(thread.is_alive())
            self.assertEqual(received[0], "auth test-secret")
            self.assertEqual(received[1]["method"], "workspace.set_auto_title")
            self.assertEqual(received[1]["params"], {"probe": True})

    def test_session_mapping_validation_and_host_scope(self):
        destination = (ENV["CMUX_SOCKET_PATH"], WORKSPACE, SURFACE)
        docker = ["docker", "exec", "-u", "user", "sandbox"]
        with tempfile.TemporaryDirectory() as root:
            mapping = Path(root) / "agent-cmux" / "bridge.json"
            record = {
                "session_id": WORKSPACE,
                "source": "untrusted",
                "surface_id": WORKSPACE,
            }
            result = subprocess.CompletedProcess(
                [], 0, json.dumps(record).encode(), b""
            )
            with (
                patch.object(bridge.subprocess, "run", return_value=result),
                patch.object(bridge.time, "time", return_value=100),
            ):
                bridge.mapping_poll(destination, docker, "/tmp/cmux-pi.test", mapping)
            self.assertEqual(
                json.loads(mapping.read_text()),
                {
                    "session_id": WORKSPACE,
                    "source": "sandbox",
                    "surface_id": SURFACE,
                    "expires_at": 160,
                },
            )
            self.assertEqual(mapping.stat().st_mode & 0o777, 0o600)
            for raw in (b"x" * 2049, b"[]", b"{}", b'{"session_id":"invalid"}'):
                with (
                    self.subTest(raw=raw[:40]),
                    patch.object(
                        bridge.subprocess,
                        "run",
                        return_value=subprocess.CompletedProcess([], 0, raw, b""),
                    ),
                    self.assertRaises(ValueError),
                ):
                    bridge.mapping_poll(
                        destination, docker, "/tmp/cmux-pi.test", mapping
                    )

    def test_mapping_without_naming_and_worker_cleanup(self):
        with (
            tempfile.TemporaryDirectory() as root,
            patch.dict(os.environ, {"XDG_STATE_HOME": root}),
        ):
            mapping = Path(root) / "agent-cmux" / "cmux-pi.test.json"
            stop = Mock()
            stop.is_set.side_effect = [False, False, True]
            seen = []
            stop.wait.side_effect = lambda _: seen.append(mapping.exists())
            results = [
                subprocess.CompletedProcess(
                    [], 0, json.dumps({"session_id": WORKSPACE}).encode(), b""
                ),
                subprocess.CompletedProcess([], 0, b"{}", b""),
            ]
            with (
                patch.object(bridge.subprocess, "run", side_effect=results),
                patch.object(
                    bridge, "naming_poll", side_effect=OSError("naming unavailable")
                ),
            ):
                self.naming_worker(
                    (ENV["CMUX_SOCKET_PATH"], WORKSPACE, SURFACE),
                    ["docker", "exec", "sandbox"],
                    "/tmp/cmux-pi.test",
                    stop,
                )
            self.assertEqual(seen, [True, False])
            self.assertFalse(mapping.exists())
            stop.is_set.side_effect = [False, True]
            with (
                patch.object(bridge.subprocess, "run", return_value=results[0]),
                patch.object(
                    bridge, "naming_poll", side_effect=OSError("naming unavailable")
                ),
            ):
                self.naming_worker(
                    (ENV["CMUX_SOCKET_PATH"], WORKSPACE, SURFACE),
                    ["docker", "exec", "sandbox"],
                    "/tmp/cmux-pi.test",
                    stop,
                )
            self.assertEqual(seen, [True, False, True])
            self.assertFalse(mapping.exists(), "normal exit removes a valid mapping")
            self.assertFalse(mapping.with_suffix(".tmp").exists())

    def test_naming_permission_routing_validation_and_deduplication(self):
        destination = (ENV["CMUX_SOCKET_PATH"], WORKSPACE, SURFACE)
        probe = {
            "enabled": True,
            "workspace_user_owned": False,
            "summarizer_agent": None,
        }
        record = {"epoch": WORKSPACE, "revision": 2, "title": "Debug Pi naming"}
        result = subprocess.CompletedProcess([], 0, json.dumps(record).encode(), b"")
        with (
            patch.object(
                bridge,
                "naming_rpc",
                side_effect=[probe, probe, {"panel_applied": True}],
            ) as rpc,
            patch.object(bridge.subprocess, "run", return_value=result) as run,
        ):
            identity = bridge.naming_poll(
                destination, ["docker"], "/tmp/cmux-pi.test", None
            )
        self.assertEqual(identity, (WORKSPACE, 2, record["title"]))
        self.assertEqual(
            rpc.call_args.args[1],
            {"workspace_id": WORKSPACE, "panel_id": SURFACE, "title": record["title"]},
        )
        control = json.loads(run.call_args_list[0].args[0][-1])
        self.assertTrue(control["enabled"])
        self.assertGreater(control["expires_at"], bridge.time.time())
        self.assertNotIn(SURFACE, json.dumps(run.call_args_list))
        with (
            patch.object(bridge, "naming_rpc", return_value=probe) as rpc,
            patch.object(bridge.subprocess, "run", return_value=result),
        ):
            self.assertEqual(
                bridge.naming_poll(
                    destination, ["docker"], "/tmp/cmux-pi.test", identity
                ),
                identity,
            )
        self.assertEqual(rpc.call_count, 1, "unchanged results are not reapplied")

        for change in (
            {"enabled": False},
            {"summarizer_agent": "claude"},
        ):
            with (
                self.subTest(change=change),
                patch.object(
                    bridge, "naming_rpc", return_value={**probe, **change}
                ) as rpc,
                patch.object(bridge.subprocess, "run", return_value=result) as run,
            ):
                self.assertIsNone(
                    bridge.naming_poll(
                        destination, ["docker"], "/tmp/cmux-pi.test", None
                    )
                )
                self.assertFalse(json.loads(run.call_args.args[0][-1])["enabled"])
                self.assertEqual(rpc.call_count, 1)

        for title in ("", "x" * 51, "bad\nset_status evil", "bad\x1btitle", " title"):
            with (
                self.subTest(title=title),
                patch.object(bridge, "naming_rpc", return_value=probe) as rpc,
                patch.object(
                    bridge.subprocess,
                    "run",
                    return_value=subprocess.CompletedProcess(
                        [], 0, json.dumps({**record, "title": title}).encode(), b""
                    ),
                ),
            ):
                self.assertIsNone(
                    bridge.naming_poll(
                        destination, ["docker"], "/tmp/cmux-pi.test", None
                    )
                )
                self.assertEqual(rpc.call_count, 1)

    def test_manual_workspace_name_does_not_block_panel_naming(self):
        record = {"epoch": WORKSPACE, "revision": 1, "title": "Name Pi tab"}
        result = subprocess.CompletedProcess([], 0, json.dumps(record).encode(), b"")
        # Also cover a workspace renamed while the title is being generated.
        for initially_owned in (False, True):
            with (
                self.subTest(initially_owned=initially_owned),
                patch.object(
                    bridge,
                    "naming_rpc",
                    side_effect=[
                        {"enabled": True, "workspace_user_owned": initially_owned},
                        {"enabled": True, "workspace_user_owned": True},
                        {"workspace_applied": False, "panel_applied": True},
                    ],
                ) as rpc,
                patch.object(bridge.subprocess, "run", return_value=result) as run,
            ):
                self.assertEqual(
                    bridge.naming_poll(
                        ("socket", WORKSPACE, SURFACE), ["docker"], "directory", None
                    ),
                    (WORKSPACE, 1, record["title"]),
                )
                self.assertTrue(
                    json.loads(run.call_args_list[0].args[0][-1])["enabled"]
                )
                self.assertEqual(
                    rpc.call_args.args[1],
                    {
                        "workspace_id": WORKSPACE,
                        "panel_id": SURFACE,
                        "title": record["title"],
                    },
                )

    def test_naming_rechecks_permission_before_apply(self):
        probe = {"enabled": True, "workspace_user_owned": False}
        record = {"epoch": WORKSPACE, "revision": 1, "title": "Test naming"}
        with (
            patch.object(
                bridge, "naming_rpc", side_effect=[probe, {**probe, "enabled": False}]
            ) as rpc,
            patch.object(
                bridge.subprocess,
                "run",
                return_value=subprocess.CompletedProcess(
                    [], 0, json.dumps(record).encode(), b""
                ),
            ),
        ):
            self.assertIsNone(
                bridge.naming_poll(
                    ("socket", WORKSPACE, SURFACE), ["docker"], "directory", None
                )
            )
        self.assertEqual(rpc.call_count, 2)

    def test_naming_discards_results_changed_during_the_probe(self):
        probe = {"enabled": True, "workspace_user_owned": False}
        record = {"epoch": WORKSPACE, "revision": 1, "title": "Old topic"}
        old = subprocess.CompletedProcess([], 0, json.dumps(record).encode(), b"")
        new = subprocess.CompletedProcess(
            [], 0, json.dumps({**record, "revision": 2}).encode(), b""
        )
        with (
            patch.object(bridge, "naming_rpc", return_value=probe) as rpc,
            patch.object(bridge.subprocess, "run", side_effect=[old, new]),
        ):
            self.assertIsNone(
                bridge.naming_poll(
                    ("socket", WORKSPACE, SURFACE), ["docker"], "directory", None
                )
            )
        self.assertEqual(rpc.call_count, 2, "changed results are not applied")

    def test_naming_channel_is_atomic_and_bounds_container_output(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "naming-result").write_bytes(b"x" * 3000)
            control = '{"enabled":false}'
            result = subprocess.run(
                [sys.executable, "-c", bridge.NAMING_CHANNEL, directory, control],
                capture_output=True,
                check=True,
            )
            self.assertEqual(len(result.stdout), 2049)
            self.assertEqual((root / "naming-control").read_text(), control)
            self.assertEqual((root / "naming-control").stat().st_mode & 0o777, 0o600)
            self.assertFalse((root / "naming-control.tmp").exists())
            (root / "naming-result").unlink()
            os.mkfifo(root / "naming-result")
            result = subprocess.run(
                [sys.executable, "-c", bridge.NAMING_CHANNEL, directory, control],
                capture_output=True,
                check=True,
                timeout=3,
            )
            self.assertEqual(result.stdout, b"", "FIFOs cannot block the channel")
            (root / "naming-result").unlink()
            (root / "naming-result").symlink_to(root / "naming-control")
            result = subprocess.run(
                [sys.executable, "-c", bridge.NAMING_CHANNEL, directory, control],
                capture_output=True,
                timeout=3,
                check=False,
            )
            self.assertNotEqual(
                result.returncode, 0, "result symlinks are not followed"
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
        # Every valid read updates the hold, the unknown state does not, and cleanup releases it.
        self.assertEqual(
            [call.args[1] for call in self.hold.call_args_list],
            ["idle", "running", "running", "idle", "closed", "closed"],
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

    # --- Sleep prevention tests ---
    def test_hold_follows_running_state(self):
        command = ["/usr/bin/caffeinate", "-i", "-w", str(os.getpid())]
        with (
            patch.object(bridge.sys, "platform", "darwin"),
            patch.object(bridge.subprocess, "Popen") as launch,
        ):
            self.assertIsNone(self.hold_awake(None, "idle"))
            launch.assert_not_called()
            hold = self.hold_awake(None, "running")
            launch.assert_called_once_with(command)
            hold.poll.return_value = None
            self.assertIs(self.hold_awake(hold, "running"), hold)
            launch.assert_called_once()
            # A caffeinate that exited is started again.
            hold.poll.return_value = 0
            self.hold_awake(hold, "running")
            self.assertEqual(launch.call_count, 2)
            for state in ("idle", "closed"):
                hold = Mock()
                self.assertIsNone(self.hold_awake(hold, state))
                hold.terminate.assert_called_once()
                hold.wait.assert_called_once()
        with (
            patch.object(bridge.sys, "platform", "linux"),
            patch.object(bridge.subprocess, "Popen") as launch,
        ):
            self.assertIsNone(self.hold_awake(None, "running"))
            launch.assert_not_called()

    @unittest.skipUnless(sys.platform == "darwin", "caffeinate runs only on macOS")
    def test_real_caffeinate_hold(self):
        hold = self.hold_awake(None, "running")
        assertions = ""
        try:
            # caffeinate creates the assertion after it starts, so poll for up to 2 s.
            for _ in range(20):
                assertions = subprocess.run(
                    ["pmset", "-g", "assertions"],
                    capture_output=True,
                    text=True,
                    check=True,
                ).stdout
                if f"pid {hold.pid}(caffeinate)" in assertions:
                    break
                time.sleep(0.1)
            self.assertIn(f"pid {hold.pid}(caffeinate)", assertions)
        finally:
            self.assertIsNone(self.hold_awake(hold, "idle"))
        self.assertIsNotNone(hold.returncode)


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
