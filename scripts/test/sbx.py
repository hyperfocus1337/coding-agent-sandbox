#!/usr/bin/env python3
"""Run with python3 scripts/test/sbx.py."""

# --- Contents ---
# Imports
# Command stubs
# Recipe tests
# Test entry point

# --- Imports ---
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
IMAGE = "coding-agent-sandbox/devcontainer-sbx:local"

# --- Command stubs ---
# Both log their arguments. sbx answers `ls` with STUB_LS, and ssh-add answers `-l` with
# status 1, as an agent without keys does, when STUB_AGENT_EMPTY is set.
STUB = """#!/usr/bin/env python3
import json, os, sys
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(json.dumps([name, *args]) + "\\n")
if name == "sbx" and args[0] == "ls":
    print(os.environ.get("STUB_LS", "[]"))
if name == "ssh-add" and args == ["-l"] and os.environ.get("STUB_AGENT_EMPTY"):
    sys.exit(1)
"""


# --- Recipe tests ---
class SbxRecipeTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        # The recipe passes the physical path, and the macOS temp folder is behind a symlink.
        self.project = Path(directory.name).resolve() / "example"
        self.project.mkdir()
        bin_dir = Path(directory.name) / "bin"
        bin_dir.mkdir()
        for name in ("sbx", "ssh-add"):
            stub = bin_dir / name
            stub.write_text(STUB)
            stub.chmod(0o755)
        self.log = Path(directory.name) / "log"
        self.env = {
            **os.environ,
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "HOME": directory.name,
            "STUB_LOG": str(self.log),
        }
        self.env.pop("SBX_SSH_KEYS", None)

    def just(self, *args, **env):
        return subprocess.run(
            ["just", "--justfile", str(ROOT / "Justfile"), "sbx", *args],
            check=False,
            capture_output=True,
            text=True,
            cwd=self.project.parent,
            env={**self.env, **env},
        )

    def calls(self, name):
        lines = self.log.read_text().splitlines() if self.log.exists() else []
        return [call[1:] for call in map(json.loads, lines) if call[0] == name]

    def test_keys_loads_only_the_named_keys(self):
        result = self.just("keys", SBX_SSH_KEYS="work-key /keys/other-key")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.calls("ssh-add"),
            [
                ["-q", "--apple-use-keychain", f"{self.env['HOME']}/.ssh/work-key"],
                ["-q", "--apple-use-keychain", "/keys/other-key"],
                ["-l"],
            ],
        )
        self.assertEqual(result.stderr, "")

    def test_keys_warns_and_goes_on_when_the_agent_is_empty(self):
        result = self.just("keys", STUB_AGENT_EMPTY="1")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("ssh-add"), [["-l"]])
        self.assertIn("Warning: the SSH agent has no keys", result.stderr)

    def test_run_creates_a_sandbox_with_the_template_and_the_kit(self):
        result = self.just("run", "claude", "example", "--", "--continue")

        self.assertEqual(result.returncode, 0, result.stderr)
        ls, run = self.calls("sbx")
        self.assertEqual(ls, ["ls", "--format", "json"])
        self.assertEqual(run[:5], ["run", "--pull", "never", "--template", IMAGE])
        self.assertEqual(run[5], "--kit")
        self.assertTrue(run[6].endswith("/sbx/kits/agent-state"), run[6])
        self.assertTrue(Path(run[6], "spec.yaml").is_file(), run[6])
        self.assertEqual(run[7:], ["claude", str(self.project), "--", "--continue"])

    def test_run_starts_the_sandbox_that_exists_by_its_name(self):
        mount = f"{self.project}:{self.project}"
        sandboxes = [
            {"name": "codex-example", "agent": "codex", "mounts": [mount]},
            {"name": "claude-other", "agent": "claude", "mounts": ["/other:/other"]},
            {"name": "claude-example", "agent": "claude", "mounts": [mount, "/a:/b"]},
        ]

        result = self.just("run", "claude", "example", STUB_LS=json.dumps(sandboxes))

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("sbx")[1], ["run", "--name", "claude-example"])


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
