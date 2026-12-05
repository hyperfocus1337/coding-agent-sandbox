#!/usr/bin/env python3
"""Run with python3 scripts/test/backup.py."""

# --- Contents ---
# Imports
# Docker stub
# Backup tests
# Restore tests
# Test entry point

# --- Imports ---
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "container" / "backup.sh"
IMAGE = "restic/restic:0.19.1"
PREFIX = "coding-agent-sandbox-"

# --- Docker stub ---
# Logs its arguments, answers `docker inspect` with STUB_RUNNING, and answers the
# restic `ls --json` with a snapshot that holds the volumes in STUB_STORED.
STUB = """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
args = sys.argv[1:]
if args[0] == "inspect":
    print(os.environ["STUB_RUNNING"])
elif args[0] == "run" and "ls" in args:
    print(json.dumps({"struct_type": "snapshot", "id": "abcdef0123456789"}))
    print(json.dumps({"struct_type": "node", "type": "dir", "path": "/data", "name": "data"}))
    for name in os.environ["STUB_STORED"].split():
        print(json.dumps({"struct_type": "node", "type": "dir", "path": "/data/" + name, "name": name}))
        print(json.dumps({"struct_type": "node", "type": "dir", "path": "/data/" + name + "/sub", "name": "sub"}))
"""


class BackupTestCase(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = Path(directory.name)
        stub = self.dir / "docker"
        stub.write_text(STUB)
        stub.chmod(0o755)
        self.log = self.dir / "log"
        self.repo = self.dir / "repo"
        self.password = self.dir / "password"
        self.env = {
            **os.environ,
            "PATH": f"{self.dir}:{os.environ['PATH']}",
            "STUB_LOG": str(self.log),
            "STUB_RUNNING": "true",
            "STUB_STORED": f"{PREFIX}claude-config {PREFIX}pi-config",
            "SANDBOX_BACKUP_REPO": str(self.repo),
            "SANDBOX_BACKUP_PASSWORD_FILE": str(self.password),
            "SANDBOX_CONFIRMED": "1",
        }

    def calls(self):
        return (
            [json.loads(line) for line in self.log.read_text().splitlines()]
            if self.log.exists()
            else []
        )

    def restic_calls(self):
        """The restic arguments of each `docker run`, after the image and --no-cache."""
        return [
            call[call.index(IMAGE) + 2 :] for call in self.calls() if call[0] == "run"
        ]

    def run_script(self, *args):
        return subprocess.run(
            ["bash", str(SCRIPT), *args],
            check=False,
            capture_output=True,
            text=True,
            env=self.env,
        )

    def existing_repo(self):
        self.repo.mkdir()
        (self.repo / "config").touch()
        self.password.write_text("secret\n")


# --- Backup tests ---
class BackupTests(BackupTestCase):
    def test_first_backup_creates_password_and_repository(self):
        result = self.run_script("backup", f"{PREFIX}claude-config")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.password.stat().st_mode & 0o777, 0o600)
        self.assertEqual(
            [args[0] for args in self.restic_calls()], ["init", "backup", "forget"]
        )

    def test_skips_editor_and_docker_volumes(self):
        self.existing_repo()
        volumes = [
            "claude-config",
            "cursor-state",
            "vscode-state",
            "docker-certs",
            "docker-data",
            "pi-config",
        ]
        self.run_script("backup", *(PREFIX + v for v in volumes))
        backup = next(c for c in self.calls() if "backup" in c)
        mounts = [backup[i + 1] for i, arg in enumerate(backup) if arg == "-v"]
        self.assertIn(f"{PREFIX}claude-config:/data/{PREFIX}claude-config:ro", mounts)
        self.assertIn(f"{PREFIX}pi-config:/data/{PREFIX}pi-config:ro", mounts)
        self.assertEqual(len([m for m in mounts if ":/data/" in m]), 2, mounts)

    def test_keeps_daily_weekly_monthly(self):
        self.existing_repo()
        self.run_script("backup", f"{PREFIX}claude-config")
        self.assertEqual(
            self.restic_calls()[-1],
            [
                "forget",
                "--keep-daily",
                "7",
                "--keep-weekly",
                "4",
                "--keep-monthly",
                "6",
                "--prune",
            ],
        )

    def test_existing_repository_without_password_stops(self):
        self.existing_repo()
        self.password.unlink()
        result = self.run_script("backup", f"{PREFIX}claude-config")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(self.calls(), [])


# --- Restore tests ---
class RestoreTests(BackupTestCase):
    def setUp(self):
        super().setUp()
        self.existing_repo()

    def test_short_name_restores_one_volume_between_stop_and_start(self):
        result = self.run_script("restore", "sandbox", "claude-config")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = [c for c in self.calls() if c[0] != "inspect"]
        self.assertEqual(calls[1], ["stop", "sandbox"])
        self.assertIn(f"{PREFIX}claude-config:/data/{PREFIX}claude-config", calls[2])
        self.assertEqual(
            self.restic_calls()[-1],
            [
                "restore",
                f"abcdef0123456789:/data/{PREFIX}claude-config",
                "--target",
                f"/data/{PREFIX}claude-config",
                "--delete",
            ],
        )
        self.assertEqual(calls[-1], ["start", "sandbox"])

    def test_all_restores_every_stored_volume(self):
        self.run_script("restore", "sandbox", "all")
        targets = [args[1] for args in self.restic_calls() if args[0] == "restore"]
        self.assertEqual(
            targets,
            [
                f"abcdef0123456789:/data/{PREFIX}claude-config",
                f"abcdef0123456789:/data/{PREFIX}pi-config",
            ],
        )

    def test_unknown_volume_stops_before_the_container_does(self):
        result = self.run_script("restore", "sandbox", "nope")
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{PREFIX}nope is not in snapshot latest", result.stderr)
        self.assertNotIn("stop", [c[0] for c in self.calls()])

    def test_stopped_container_stays_stopped(self):
        self.env["STUB_RUNNING"] = "false"
        self.run_script("restore", "sandbox", "pi-config")
        commands = [c[0] for c in self.calls()]
        self.assertNotIn("stop", commands)
        self.assertNotIn("start", commands)


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
