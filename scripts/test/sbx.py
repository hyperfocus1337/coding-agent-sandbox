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
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
IMAGE = "coding-agent-sandbox/devcontainer-sbx:local"
NAME = "coding-agent-sandbox"
CONTAINER = "coding-agent-sandbox-devcontainer"

# --- Command stubs ---
# Each logs its arguments, and `sbx secret` also logs its stdin. sbx answers `ls` with STUB_LS,
# or with STUB_LS_CREATED after a `create`, and `inspect` with STUB_INSPECT. docker answers
# `exec` with a token, as `gh auth token` does. ssh-add answers `-l` with status 1, as an agent
# without keys does, when STUB_AGENT_EMPTY is set.
STUB = """#!/usr/bin/env python3
import json, os, sys
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]
log = os.environ["STUB_LOG"]
created = os.path.exists(log) and '["sbx", "create"' in open(log).read()
call = [name, *args]
if name == "sbx" and args[0] == "secret":
    call.append(sys.stdin.read())
with open(log, "a") as file:
    file.write(json.dumps(call) + "\\n")
if name == "sbx" and args[0] == "ls":
    print(os.environ.get("STUB_LS_CREATED" if created else "STUB_LS", "[]"))
if name == "sbx" and args[0] == "inspect":
    print(os.environ["STUB_INSPECT"])
if name == "docker" and args[0] == "exec":
    print("example-token")
if name == "ssh-add" and args == ["-l"] and os.environ.get("STUB_AGENT_EMPTY"):
    sys.exit(1)
"""


# --- Recipe tests ---
class SbxRecipeTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        # The recipes pass physical paths, and the macOS temp folder is behind a symlink.
        self.home = Path(directory.name).resolve()
        # A copy of the recipes in a repository of its own, so the recipes read the config/ and
        # the compose override of the test, not the ones of this checkout.
        self.root = self.home / "Repositories" / "acme" / "sandbox"
        self.root.mkdir(parents=True)
        shutil.copy(ROOT / "Justfile", self.root)
        shutil.copytree(ROOT / "sbx", self.root / "sbx")
        for folder in ("projects", "sbx"):
            shutil.copytree(ROOT / "scripts" / folder, self.root / "scripts" / folder)
        subprocess.run(["git", "init", "--quiet", str(self.root)], check=True)
        self.project = self.home / "Repositories" / "acme" / "example"
        self.project.mkdir()
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        for name in ("sbx", "ssh-add", "docker"):
            stub = bin_dir / name
            stub.write_text(STUB)
            stub.chmod(0o755)
        self.log = self.home / "log"
        self.env = {
            **os.environ,
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "HOME": str(self.home),
            "STUB_LOG": str(self.log),
            "COLORTERM": "truecolor",
            "TERM_PROGRAM": "ghostty",
        }
        self.env.pop("SBX_SSH_KEYS", None)
        # The sandbox as `sbx ls` shows it: this repository at its host path, and the group
        self.sandbox = json.dumps(
            [
                {
                    "name": NAME,
                    "agent": "shell",
                    "mounts": [
                        f"{self.root}:{self.root}",
                        f"{self.project.parent}:/workspaces/groups/acme",
                        f"{self.home}/kit/ssh:/home/agent/.ssh",
                    ],
                }
            ]
        )

    def just(self, *args, **env):
        return subprocess.run(
            ["just", "--justfile", str(self.root / "Justfile"), "sbx", *args],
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
                ["-q", "--apple-use-keychain", f"{self.home}/.ssh/work-key"],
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

    def test_create_mounts_the_folders_of_the_compose_override(self):
        override = self.root / ".devcontainer" / "docker-compose.override.yml"
        override.parent.mkdir()
        override.write_text(
            "services:\n"
            "  sandbox:\n"
            "    volumes:\n"
            "      - ../config/.gitconfig:/home/agent/.gitconfig:ro\n"
            "      - ${HOME}/Repositories/acme:/workspaces/groups/acme:delegated\n"
            "      - /data/example:/workspaces/projects/example\n"
        )

        result = self.just("create")

        self.assertEqual(result.returncode, 0, result.stderr)
        ls, create = self.calls("sbx")
        self.assertEqual(ls, ["ls", "--format", "json"])
        self.assertEqual(
            create,
            [
                *("create", "--pull", "never", "--template", IMAGE),
                *("--kit", f"{self.root}/sbx/kits/agent-state", "--name", NAME),
                *(
                    "-e",
                    "MISE_TRUSTED_CONFIG_PATHS=/workspaces",
                    "shell",
                    str(self.root),
                ),
                f"{self.home}/Repositories/acme:/workspaces/groups/acme",
                "/data/example:/workspaces/projects/example",
            ],
        )

    def test_create_keeps_the_sandbox_that_exists(self):
        result = self.just("create", STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("sbx"), [["ls", "--format", "json"]])

    def test_run_creates_the_sandbox_and_starts_the_agent_at_the_mount_of_the_folder(
        self,
    ):
        result = self.just(
            "run", "claude", "example", "--continue", STUB_LS_CREATED=self.sandbox
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls("sbx")
        self.assertEqual([call[0] for call in calls], ["ls", "create", "ls", "exec"])
        self.assertEqual(
            calls[-1],
            [
                *(
                    "exec",
                    "-it",
                    "-e",
                    "COLORTERM=truecolor",
                    "-e",
                    "TERM_PROGRAM=ghostty",
                ),
                *("-w", "/workspaces/groups/acme/example", NAME),
                *("claude", "--dangerously-skip-permissions", "--continue"),
            ],
        )

    def test_run_prefers_the_mount_below_workspaces_and_runs_another_command_as_it_is(
        self,
    ):
        result = self.just("run", "fish", str(self.root / "sbx"), STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.calls("sbx")[-1][6:],
            ["-w", "/workspaces/groups/acme/sandbox/sbx", NAME, "fish"],
        )

    def test_run_refuses_a_folder_that_the_sandbox_does_not_mount(self):
        result = self.just("run", "claude", str(self.home), STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 1)
        self.assertIn(f"The sandbox does not mount {self.home}.", result.stderr)
        self.assertNotIn("exec", [call[0] for call in self.calls("sbx")])

    def test_seed_fills_the_empty_folders_and_copies_the_git_and_ssh_files(self):
        kit = self.home / "kit"
        paths = (".claude", ".codex", ".config/git", ".ssh")
        mounts = {
            f"/home/agent/{path}": str(kit / path.replace("/", "-")) for path in paths
        }
        for folder in mounts.values():
            Path(folder).mkdir(parents=True)
        (kit / ".codex" / "auth.json").write_text("{}")
        (self.root / "config" / ".ssh").mkdir(parents=True)
        (self.root / "config" / ".gitconfig").write_text("[user]\n\tname = Example\n")
        (self.root / "config" / ".ssh" / "config").write_text("Host example.com\n")
        (self.home / ".ssh").mkdir()
        (self.home / ".ssh" / "work-key.pub").write_text("ssh-ed25519 AAAA example\n")

        result = self.just(
            "seed",
            STUB_LS=self.sandbox,
            STUB_INSPECT=json.dumps({"mounts": mounts}),
            SBX_SSH_KEYS="work-key other-key",
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        # Not .codex, which has files, and not .ssh
        self.assertEqual(
            [call for call in self.calls("docker") if call[0] == "cp"],
            [
                [
                    "cp",
                    "-q",
                    f"{CONTAINER}:/home/agent/.claude/.",
                    str(kit / ".claude"),
                ],
                [
                    "cp",
                    "-q",
                    f"{CONTAINER}:/home/agent/.config/git/.",
                    str(kit / ".config-git"),
                ],
            ],
        )
        self.assertIn("Kept /home/agent/.codex", result.stdout)
        self.assertEqual(
            self.calls("sbx")[-1],
            ["secret", "set", "github", "--force", "example-token\n"],
        )
        name = subprocess.run(
            [
                "git",
                "config",
                "--file",
                str(kit / ".config-git" / "config"),
                "--includes",
                "user.name",
            ],
            check=True,
            capture_output=True,
            text=True,
        )
        self.assertEqual(name.stdout, "Example\n")
        self.assertEqual((kit / ".ssh" / "config").read_text(), "Host example.com\n")
        self.assertEqual(sorted(os.listdir(kit / ".ssh")), ["config", "work-key.pub"])
        self.assertIn("other-key.pub. Make it with", result.stderr)

    def test_seed_refuses_a_sandbox_from_before_the_git_mount(self):
        result = self.just("seed", STUB_LS=self.sandbox, STUB_INSPECT='{"mounts": {}}')

        self.assertEqual(result.returncode, 1)
        self.assertIn("The sandbox has no mount at ~/.config/git.", result.stderr)
        self.assertEqual(self.calls("docker"), [])


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
