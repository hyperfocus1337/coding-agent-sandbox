#!/usr/bin/env python3
"""Run with python3 scripts/test/sbx.py."""

# --- Contents ---
# Imports
# Command stubs
# Recipe tests
# Path tests
# Test entry point

# --- Imports ---
import json
import os
import shutil
import signal
import sqlite3
import subprocess
import tempfile
import time
import tomllib
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
IMAGE = "coding-agent-sandbox/template:local"
NAME = "coding-agent-sandbox"
CONTAINER = "coding-agent-sandbox-devcontainer"
CLOUD_IMAGE = "docker.io/acme/example:latest"
REGISTRY_IMAGE = "ghcr.io/acme/example:latest"
# The docker call that reads the digest of the tag of a template in a registry
INSPECT = [
    *("buildx", "imagetools", "inspect", REGISTRY_IMAGE),
    *("--format", "{{.Manifest.Digest}}"),
]

# --- Command stubs ---
# Each logs its arguments, and `sbx secret` also logs its stdin. sbx answers `ls` with STUB_LS,
# or with STUB_LS_CREATED after a `create`, or fails with STUB_LS_FAILS, as sbx does without the
# Docker sign-in. sbx answers `inspect` with STUB_INSPECT, and an `exec` of
# `claude agents --json` with STUB_AGENTS. docker answers
# `exec` with a token, as `gh auth token` does, and `cp` writes STUB_CP as history.jsonl into
# the target. ssh-add answers `-l` with status 1, as an agent without keys does, when
# STUB_AGENT_EMPTY is set. With STUB_HOLD, an `sbx exec -it` runs until a signal stops it. docker
# answers the `ls` of restic with a snapshot that holds the folders in STUB_STORED. With
# STUB_CLOUD_CP, `sbx --cloud cp` keeps the file that goes up there, and gives it back on the way
# down. docker answers `buildx imagetools inspect` with STUB_MANIFEST, or with a manifest of 1 KB.
STUB = """#!/usr/bin/env python3
import json, os, shutil, sys, time
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]
log = os.environ["STUB_LOG"]
created = os.path.exists(log) and '["sbx", "create"' in open(log).read()
call = [name, *args]
if name == "sbx" and args[0] == "secret":
    call.append(sys.stdin.read())
with open(log, "a") as file:
    file.write(json.dumps(call) + "\\n")
if name == "sbx" and "-it" in args and "STUB_HOLD" in os.environ:
    time.sleep(30)
if name == "sbx" and args[0] == "ls" and "STUB_LS_FAILS" in os.environ:
    sys.exit(1)
if name == "sbx" and args[0] == "ls":
    print(os.environ.get("STUB_LS_CREATED" if created else "STUB_LS", "[]"))
if name == "sbx" and args[0] == "exec" and args[-2:] == ["agents", "--json"]:
    print(os.environ["STUB_AGENTS"])
if name == "sbx" and args[0] == "inspect":
    print(os.environ.get("STUB_INSPECT", '{"mounts": {}}'))
if name == "docker" and args[0] == "run" and "ls" in args:
    print(json.dumps({"struct_type": "snapshot", "id": "abcdef0123456789"}))
    for stored in os.environ["STUB_STORED"].split():
        node = {"struct_type": "node", "type": "dir", "path": "/data/" + stored, "name": stored}
        print(json.dumps(node))
if name == "docker" and args[0] == "exec":
    print("example-token")
if name == "docker" and args[0] == "cp" and "STUB_CP" in os.environ:
    with open(os.path.join(args[-1], "history.jsonl"), "w") as file:
        file.write(os.environ["STUB_CP"])
if name == "sbx" and args[:2] == ["--cloud", "cp"] and "STUB_CLOUD_CP" in os.environ:
    if ":" in args[3]:
        shutil.copy(args[2], os.environ["STUB_CLOUD_CP"])
    else:
        shutil.copy(os.environ["STUB_CLOUD_CP"], args[3])
if name == "docker" and args[:3] == ["buildx", "imagetools", "inspect"]:
    print(os.environ.get("STUB_MANIFEST", '{"layers": [{"size": 1000}]}'))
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
        # the mount list of the test, not the ones of this checkout.
        self.root = self.home / "Repositories" / "acme" / "sandbox"
        self.root.mkdir(parents=True)
        shutil.copy(ROOT / "Justfile", self.root)
        shutil.copytree(ROOT / "sbx", self.root / "sbx")
        for folder in ("agents", "projects", "sbx"):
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
        # Where create.sh writes the template of the sandbox, for outdated.sh
        self.template = (
            self.home / ".local" / "state" / "coding-agent-sandbox" / "template" / NAME
        )
        (self.home / "tmp").mkdir()
        self.env = {
            **os.environ,
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "HOME": str(self.home),
            "TMPDIR": f"{self.home}/tmp/",
            "STUB_LOG": str(self.log),
            "COLORTERM": "truecolor",
            "TERM_PROGRAM": "ghostty",
        }
        # The tests run in Herdr too, so no test keeps a resume command on its terminal
        for name in (
            *("SBX_NAME", "SBX_SSH_KEYS", "SBX_CLOUD_IMAGE", "SBX_CLOUD_TTL"),
            *("AGENT_RESUME", "AGENT_RESUME_ID"),
        ):
            self.env.pop(name, None)
        # The local template, which needs no registry. Without the variable, the template is
        # the one of GHCR.
        self.env["SBX_TEMPLATE"] = ""
        # The sandbox as `sbx ls` shows it: the group at its host path, and a folder of the kit
        self.sandbox = json.dumps(
            [
                {
                    "name": NAME,
                    "agent": "shell",
                    "mounts": [
                        f"{self.project.parent}:{self.project.parent}",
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

    def test_access_overview_loads_the_keys_before_the_probe(self):
        result = self.just("access-overview", SBX_SSH_KEYS="work-key")

        self.assertEqual(result.returncode, 0, result.stderr)
        log = [json.loads(line)[:2] for line in self.log.read_text().splitlines()]
        self.assertEqual(log, [["ssh-add", "-q"], ["ssh-add", "-l"], ["sbx", "exec"]])

    def write_mounts(self):
        mounts = self.root / "sbx" / "mounts.yml"
        mounts.parent.mkdir(exist_ok=True)
        mounts.write_text(
            "services:\n"
            "  sandbox:\n"
            "    volumes:\n"
            "      - ../config/.gitconfig:/home/agent/.gitconfig:ro\n"
            "      - /data/example:/workspaces/projects/example\n"
            "      - ${HOME}/Repositories/acme:/workspaces/groups/acme:delegated\n"
        )

    def test_create_mounts_the_folders_of_the_mount_list_at_their_host_paths(
        self,
    ):
        self.write_mounts()
        changes = self.home / ".local" / "state" / "agent-changes"

        result = self.just("create")

        self.assertEqual(result.returncode, 0, result.stderr)
        ls, create, git, inspect, config = self.calls("sbx")
        self.assertEqual(ls, ["ls", "--format", "json"])
        # The new sandbox moves the git settings that sbx wrote into a shared folder
        self.assertEqual(
            git,
            [
                "exec",
                NAME,
                "bash",
                f"{self.root}/scripts/sbx/setup/sandbox/git-config.sh",
            ],
        )
        # It then links the shared folders of the kit below one folder on the Mac
        self.assertEqual(inspect, ["inspect", NAME, "--format", "json"])
        # The new disk gets the agent config of the repository next to this one
        self.assertEqual(
            config,
            [
                *("exec", NAME, "bash"),
                f"{self.root}/scripts/sbx/setup/sandbox/agent-config.sh",
                f"{self.root.parent}/coding-agent-config",
            ],
        )
        self.assertEqual(
            create,
            [
                *("create", "--pull", "never", "--template", IMAGE),
                *("--kit", f"{self.root}/sbx/kits/agent-state", "--name", NAME),
                # The mount that holds the repository of the recipes is the first folder
                "-e",
                f"MISE_TRUSTED_CONFIG_PATHS={self.home}/Repositories/acme:/data/example",
                *("-e", "NODE_OPTIONS=--max-old-space-size=4096"),
                *("-e", "PI_OAUTH_CALLBACK_HOST=0.0.0.0"),
                *("shell", f"{self.home}/Repositories/acme", "/data/example"),
                # The folder of pasted images, read-only, and the change logs of the agents.
                # This home has no clipboard folder of Raycast.
                f"{self.home}/tmp:{self.home}/tmp:ro",
                f"{changes}:/home/agent/.local/state/agent-changes",
            ],
        )
        self.assertTrue(changes.is_dir())
        # The local template needs no registry, and outdated.sh finds it without a digest
        self.assertEqual(self.calls("docker"), [])
        self.assertEqual(self.template.read_text(), f"{IMAGE}\n")

    def test_create_keeps_the_sandbox_that_exists(self):
        result = self.just("create", STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("sbx"), [["ls", "--format", "json"]])

    def test_create_stops_when_sbx_refuses_the_list(self):
        result = self.just("create", STUB_LS_FAILS="1")

        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.calls("sbx"), [["ls", "--format", "json"]])

    def test_create_takes_a_template_of_a_registry_at_the_digest_of_its_tag(self):
        result = self.just(
            "create", SBX_TEMPLATE=REGISTRY_IMAGE, STUB_MANIFEST="sha256:abc"
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("docker"), [INSPECT])
        self.assertEqual(
            self.calls("sbx")[1][:5],
            [
                *("create", "--pull", "missing"),
                *("--template", "ghcr.io/acme/example@sha256:abc"),
            ],
        )
        self.assertEqual(self.template.read_text(), f"{REGISTRY_IMAGE} sha256:abc\n")

    def test_pull_template_gets_the_template_with_a_sandbox_that_it_removes(self):
        result = self.just(
            "pull-template",
            SBX_TEMPLATE=REGISTRY_IMAGE,
            STUB_MANIFEST="sha256:abc",
            STUB_LS=self.sandbox,
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("docker"), [INSPECT])
        self.assertEqual(
            self.calls("sbx"),
            [
                ["ls", "--format", "json"],
                [
                    *("--no-input", "create", "--pull", "missing"),
                    *("--template", "ghcr.io/acme/example@sha256:abc"),
                    *("--name", f"{NAME}-pull", "--cpus", "2", "--memory", "2g"),
                    "shell",
                ],
                ["rm", "--force", f"{NAME}-pull"],
            ],
        )

    def test_pull_template_keeps_a_sandbox_that_it_did_not_make(self):
        result = self.just(
            "pull-template",
            SBX_TEMPLATE=REGISTRY_IMAGE,
            STUB_MANIFEST="sha256:abc",
            STUB_LS=json.dumps([{"name": f"{NAME}-pull"}]),
        )

        self.assertEqual(result.returncode, 1)
        self.assertIn(f"the sandbox {NAME}-pull exists", result.stderr)
        self.assertEqual(self.calls("sbx"), [["ls", "--format", "json"]])

    def test_pull_template_has_nothing_to_do_for_the_local_template(self):
        result = self.just("pull-template", STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls("sbx") + self.calls("docker"), [])

    def test_create_takes_the_template_of_ghcr_without_a_named_template(self):
        del self.env["SBX_TEMPLATE"]

        result = self.just("create", STUB_MANIFEST="sha256:abc")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.calls("sbx")[1][3:5],
            [
                "--template",
                "ghcr.io/hyperfocus1337/coding-agent-sandbox/template@sha256:abc",
            ],
        )

    def test_outdated_compares_the_digest_of_the_create_with_the_registry(self):
        self.template.parent.mkdir(parents=True)
        for record, now, ls, answer in (
            (f"{REGISTRY_IMAGE} sha256:abc", "sha256:abc", self.sandbox, "current"),
            (f"{REGISTRY_IMAGE} sha256:abc", "sha256:def", self.sandbox, "outdated"),
            (IMAGE, "sha256:def", self.sandbox, "local"),
            (f"{REGISTRY_IMAGE} sha256:abc", "sha256:def", "[]", "missing"),
        ):
            with self.subTest(answer):
                self.log.unlink(missing_ok=True)
                self.template.write_text(record + "\n")

                result = self.just("outdated", STUB_MANIFEST=now, STUB_LS=ls)

                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.split(":")[0], answer)
                # Only a template of a registry needs the registry
                self.assertEqual(
                    self.calls("docker"),
                    [INSPECT] if answer in ("current", "outdated") else [],
                )

    def test_outdated_names_a_sandbox_without_a_record_local(self):
        result = self.just("outdated", STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.split(":")[0], "local")

    def test_run_creates_the_sandbox_and_starts_the_agent_in_the_folder(self):
        result = self.just(
            "run", "claude", "example", "--continue", STUB_LS_CREATED=self.sandbox
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls("sbx")
        self.assertEqual(
            [call[0] for call in calls],
            ["ls", "create", "exec", "inspect", "exec", "ls", "exec"],
        )
        # exec.sh starts the session, with its mark on the processes of the agent
        self.assertEqual(
            calls[-1][:6],
            ["exec", "-it", "-e", "COLORTERM=truecolor", "-e", "TERM_PROGRAM=ghostty"],
        )
        self.assertRegex(calls[-1][7], r"^AGENT_EXEC_ID=[0-9A-Fa-f-]{36}$")
        self.assertEqual(
            calls[-1][8:],
            [
                *("-w", str(self.project), NAME),
                # The mark that `just sbx agents` reads
                *("env", "AGENT_NAME=claude"),
                *("claude", "--dangerously-skip-permissions", "--continue"),
            ],
        )

    def test_run_runs_another_command_as_it_is(self):
        result = self.just("run", "fish", str(self.root / "sbx"), STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.calls("sbx")[-1][8:],
            ["-w", str(self.root / "sbx"), NAME, "fish"],
        )

    def test_run_starts_pi_with_its_notify_extension(self):
        result = self.just("run", "pi", "example", "--continue", STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 0, result.stderr)
        fish, flag, command, *arguments = self.calls("sbx")[-1][13:]
        # Without `--`, fish takes an option of Pi as its own
        self.assertEqual([fish, flag, arguments], ["fish", "-c", ["--", "--continue"]])
        self.assertRegex(
            command,
            r"^exec pi --approve --extension \(begin; .*notify\.ts'\) \$argv$",
        )

    # --- cbx recipe tests ---
    def test_projects_lists_the_keys_and_resolves_a_name_to_its_folder(self):
        self.write_mounts()
        (self.project / ".git").mkdir()
        group = self.project.parent

        self.assertEqual(self.just("projects").stdout, "acme/example\nacme/sandbox\n")
        for target, folder in (
            ("example", self.project),
            ("acme/sandbox", self.root),
            ("acme", group),
            (str(self.root / "sbx"), self.root / "sbx"),
        ):
            result = self.just("resolve-project", target)
            self.assertEqual(result.stdout, f"{folder}\n", result.stderr)
        # A name that no project has, and a folder that no mount holds
        for target in ("other", str(self.home)):
            result = self.just("resolve-project", target)
            self.assertEqual((result.returncode, result.stdout), (1, ""))

    def test_table_names_the_state_of_each_mount(self):
        self.write_mounts()
        (self.project / ".git").mkdir()
        sandbox = json.loads(self.sandbox)
        sandbox[0]["mounts"].append(f"{self.home}/other:{self.home}/other")

        result = self.just("projects", "--table", STUB_LS=json.dumps(sandbox))

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            [line.split() for line in result.stdout.splitlines()[1:]],
            [
                ["folder", "other", "unlisted", "-", "~/other"],
                ["group", "acme", "mounted", "2", "~/Repositories/acme"],
                ["project", "example", "missing", "-", "/data/example"],
            ],
        )
        # Without a sandbox, a mount whose folder exists waits for one
        self.assertIn("pending", self.just("projects", "--table").stdout)
        self.assertEqual(
            self.just("projects", "--group", STUB_LS=self.sandbox).stdout,
            "acme (group, mounted, repos: 2)  ~/Repositories/acme\n"
            "  acme/example\n  acme/sandbox\n\n"
            "example (project, missing)  /data/example\n",
        )

    def test_mount_path_names_a_folder_as_the_mount_recipes_do(self):
        self.write_mounts()
        (self.project / ".git").mkdir()

        for target, path in (
            ("example", "groups/acme/example"),
            ("acme", "groups/acme"),
            (str(self.root / "sbx"), "groups/acme/sandbox/sbx"),
        ):
            result = self.just("mount-path", target)
            self.assertEqual(result.stdout, f"{path}\n", result.stderr)
        self.assertEqual(self.just("mount-path", "other").returncode, 1)

    def test_status_names_the_state_of_the_sandbox(self):
        stopped = json.dumps([{**json.loads(self.sandbox)[0], "status": "stopped"}])

        self.assertEqual(self.just("status", STUB_LS=stopped).stdout, "stopped\n")
        self.assertEqual(self.just("status").stdout, "missing\n")

    def test_herdr_runs_its_command_only_in_a_sandbox_that_runs(self):
        def herdr(status):
            return subprocess.run(
                [
                    "bash",
                    self.root / "scripts/sbx/run/herdr.sh",
                    NAME,
                    "sh",
                    "-c",
                    "true",
                ],
                check=False,
                capture_output=True,
                text=True,
                env={
                    **self.env,
                    "STUB_LS": json.dumps([{"name": NAME, "status": status}]),
                },
            )

        self.assertEqual(herdr("stopped").returncode, 1)
        self.assertEqual(self.calls("sbx"), [["ls", "--format", "json"]])
        self.assertEqual(herdr("running").returncode, 0)
        self.assertEqual(
            self.calls("sbx")[-1], ["exec", "-i", NAME, "sh", "-c", "true"]
        )

    def test_top_stops_the_view_in_the_sandbox_when_the_terminal_closes(self):
        def wait_for_calls(count):
            end = time.monotonic() + 10
            while len(self.calls("sbx")) < count:
                self.assertLess(time.monotonic(), end, "timed out")
                time.sleep(0.05)

        view = subprocess.Popen(
            ["bash", str(ROOT / "scripts" / "sbx" / "run" / "top.sh"), NAME, "--stats"],
            stdin=subprocess.DEVNULL,
            env={**self.env, "STUB_HOLD": "1"},
        )
        wait_for_calls(1)
        view.send_signal(signal.SIGHUP)
        self.assertEqual(view.wait(timeout=10), 129)
        # The stop goes on after the script is gone
        wait_for_calls(2)
        launch, stop = self.calls("sbx")
        self.assertEqual(launch[:5], ["exec", "-it", "-u", "agent", "-e"])
        self.assertEqual(launch[6:], [NAME, "vmstat", "-w", "-S", "M", "2"])
        self.assertEqual(stop[:6], ["exec", "-u", "root", NAME, "sh", "-c"])
        self.assertEqual(stop[7:], ["sh", launch[5].removeprefix("TOP_VIEW_ID=")])

    def backup(self, *args, **options):
        """Run a backup recipe on a sandbox with two shared folders and a snapshot of both."""
        password = self.home / "password"
        password.write_text("example\n")
        mounts = {"/home/agent/.claude": "/kit/a b", "/home/agent/.config/gh": "/kit/c"}
        env = {
            **self.env,
            "SANDBOX_BACKUP_REPO": str(self.home / "repo"),
            "SANDBOX_BACKUP_PASSWORD_FILE": str(password),
            "STUB_INSPECT": json.dumps({"mounts": mounts}),
            "STUB_LS": json.dumps([{"name": NAME, "status": "running"}]),
            "STUB_STORED": ".claude .config-gh",
        }
        return subprocess.run(
            ["just", "--justfile", str(self.root / "Justfile"), "sbx", *args],
            check=False,
            capture_output=True,
            text=True,
            env=env,
            **options,
        )

    def test_backup_mounts_each_shared_folder_at_its_name(self):
        result = self.backup("backup")

        self.assertEqual(result.returncode, 0, result.stderr)
        commands = [call for call in self.calls("docker") if "backup" in call]
        mounts = [c[i + 1] for c in commands for i, arg in enumerate(c) if arg == "-v"]
        self.assertIn("/kit/a b:/data/.claude:ro", mounts)
        self.assertIn("/kit/c:/data/.config-gh:ro", mounts)

    def test_restore_takes_a_path_and_runs_between_stop_and_start(self):
        result = self.backup("restore", ".config/gh", input="y\n")

        self.assertEqual(result.returncode, 0, result.stderr)
        lines = [json.loads(line) for line in self.log.read_text().splitlines()]
        stop = lines.index(["sbx", "stop", NAME])
        restore = next(i for i, call in enumerate(lines) if "restore" in call)
        self.assertLess(stop, restore)
        self.assertIn("/kit/c:/data/.config-gh", lines[restore])
        # restic cannot set the macOS attributes again on a read-only file
        self.assertEqual(lines[restore][-2:], ["--exclude-xattr", "com.apple.*"])
        self.assertEqual(lines[-1], ["sbx", "exec", NAME, "true"])

    def test_restore_without_a_yes_stops_nothing(self):
        result = self.backup("restore", "all", input="n\n")

        self.assertEqual(result.returncode, 1)
        self.assertNotIn(["stop", NAME], self.calls("sbx"))
        self.assertEqual([c for c in self.calls("docker") if "restore" in c], [])

    def test_sessions_end_each_resume_command_in_the_folder_of_the_session(self):
        agents = json.dumps(
            [
                {
                    "sessionId": "0e015fb1-3d05-45bd-b882-51b4b4d120d7",
                    "cwd": str(self.project),
                    "name": "example-01",
                    "status": "busy",
                }
            ]
        )

        result = self.just("sessions", "cbx resume claude", STUB_AGENTS=agents)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            result.stdout,
            "acme/example (example-01, busy): cbx resume claude "
            f"0e015fb1-3d05-45bd-b882-51b4b4d120d7 {self.project}\n",
        )

    def test_run_uses_the_sandbox_that_sbx_name_names(self):
        other = json.dumps([{**json.loads(self.sandbox)[0], "name": "example"}])

        result = self.just(
            "run", "fish", "example", SBX_NAME="example", STUB_LS_CREATED=other
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls("sbx")
        self.assertEqual(
            [call[0] for call in calls],
            ["ls", "create", "exec", "inspect", "exec", "ls", "exec"],
        )
        self.assertEqual(calls[1][calls[1].index("--name") + 1], "example")
        self.assertEqual(calls[-1][8:], ["-w", str(self.project), "example", "fish"])

    def test_run_refuses_a_folder_that_the_sandbox_does_not_mount_at_its_host_path(
        self,
    ):
        kit = self.home / "kit" / "ssh"
        kit.mkdir(parents=True)

        result = self.just("run", "claude", str(kit), STUB_LS=self.sandbox)

        self.assertEqual(result.returncode, 1)
        self.assertIn(f"The sandbox does not mount {kit}.", result.stderr)
        self.assertNotIn("exec", [call[0] for call in self.calls("sbx")])

    def test_seed_fills_the_empty_folders_and_writes_the_files_of_the_sandbox(self):
        kit = self.home / "kit"
        paths = (
            *(".claude", ".codex", ".config/git", ".ssh"),
            *(".config/direnv", ".config/herdr-core"),
        )
        mounts = {
            f"/home/agent/{path}": str(kit / path.replace("/", "-")) for path in paths
        }
        for folder in mounts.values():
            Path(folder).mkdir(parents=True)
        (kit / ".codex" / "auth.json").write_text("{}")
        (self.root / "config" / ".ssh").mkdir(parents=True)
        (self.root / "config" / "herdr-core").mkdir()
        (self.root / "config" / "herdr-core" / "config.toml").write_text("shell = []\n")
        (self.root / "config" / ".gitconfig").write_text("[user]\n\tname = Example\n")
        ssh_config = "Host example.com\n  ControlPath ~/.ssh/sockets/%r@%h:%p\n"
        (self.root / "config" / ".ssh" / "config").write_text(ssh_config)
        (self.home / ".ssh").mkdir()
        (self.home / ".ssh" / "work-key.pub").write_text("ssh-ed25519 AAAA example\n")
        self.write_mounts()

        result = self.just(
            "seed",
            STUB_LS=self.sandbox,
            STUB_INSPECT=json.dumps({"mounts": mounts}),
            STUB_CP='{"project":"/workspaces/groups/acme/example"}\n',
            SBX_SSH_KEYS="work-key other-key",
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        # Not .codex, which has files, and not .ssh and herdr-core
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
                [
                    "cp",
                    "-q",
                    f"{CONTAINER}:/home/agent/.config/direnv/.",
                    str(kit / ".config-direnv"),
                ],
            ],
        )
        # direnv approves the folders of the sandbox, not /workspaces
        direnv = tomllib.loads((kit / ".config-direnv" / "direnv.toml").read_text())
        self.assertEqual(
            direnv["whitelist"]["prefix"],
            [str(self.root), "/data/example", f"{self.home}/Repositories/acme"],
        )
        self.assertEqual(
            (kit / ".config-herdr-core" / "config.toml").read_text(), "shell = []\n"
        )
        self.assertIn("Kept /home/agent/.codex", result.stdout)
        # The copy names the folder on the Mac, not the mount of the devcontainer
        self.assertEqual(
            (kit / ".claude" / "history.jsonl").read_text(),
            f'{{"project":"{self.home}/Repositories/acme/example"}}\n',
        )
        self.assertEqual(
            self.calls("sbx")[-1],
            ["secret", "set", "github", "--force", "example-token\n"],
        )
        self.assertEqual(
            (kit / ".config-git" / "gitconfig").read_text(),
            "[user]\n\tname = Example\n",
        )
        self.assertEqual((kit / ".ssh" / "config").read_text(), ssh_config)
        # The folder of the ControlPath, which ssh does not make
        self.assertEqual(
            sorted(os.listdir(kit / ".ssh")), ["config", "sockets", "work-key.pub"]
        )
        self.assertIn("other-key.pub. Make it with", result.stderr)

    def test_home_links_each_shared_folder_at_its_path_below_the_home(self):
        kit = self.home / "kit"
        mounts = {
            "/home/agent/.claude": str(kit / "claude"),
            "/home/agent/.config/git": str(kit / "git"),
        }
        (kit / "claude" / "projects").mkdir(parents=True)

        self.just("home", STUB_INSPECT=json.dumps({"mounts": mounts}))
        result = self.just("home", STUB_INSPECT=json.dumps({"mounts": mounts}))

        self.assertEqual(result.returncode, 0, result.stderr)

        links = self.home / ".local" / "state" / "coding-agent-sandbox" / "home"
        self.assertEqual(result.stdout, f"{links}\n")
        self.assertTrue((links / ".claude" / "projects").is_dir())
        self.assertEqual(os.readlink(links / ".config" / "git"), str(kit / "git"))

    def test_git_config_moves_the_lines_of_the_sandbox_to_its_own_file(self):
        shared = self.home / ".config" / "git" / "config"
        shared.parent.mkdir(parents=True)
        managed = '[hook "example"]\n\tevent = pre-commit\n'
        shared.write_text(managed)
        for key, value in (
            ("include.path", "gitconfig"),
            ("safe.directory", "/data/example"),
            ("core.checkStat", "minimal"),
        ):
            subprocess.run(["git", "config", "--file", shared, key, value], check=True)

        for _ in range(2):
            subprocess.run(
                [
                    "bash",
                    ROOT / "scripts" / "sbx" / "setup" / "sandbox" / "git-config.sh",
                ],
                check=True,
                env=self.env,
            )

        # The shared file is again the file that chezmoi wrote
        self.assertEqual(shared.read_text(), managed)
        own = subprocess.run(
            ["git", "config", "--file", self.home / ".gitconfig", "--list"],
            check=True,
            capture_output=True,
            text=True,
        )
        self.assertEqual(
            sorted(own.stdout.splitlines()),
            [
                "core.checkstat=minimal",
                f"include.path={self.home}/.config/git/gitconfig",
                "safe.directory=/data/example",
            ],
        )

    @unittest.skipUnless(shutil.which("chezmoi"), "needs chezmoi")
    def test_agent_config_writes_the_targets_that_a_new_disk_lost(self):
        source = self.home / "source"
        for path, text in (
            ("dot_config/fish/example.fish", "example\n"),
            ("dot_claude/rule.md", "rule\n"),
        ):
            (source / path).parent.mkdir(parents=True)
            (source / path).write_text(text)
        fish = self.home / ".config" / "fish"
        rule = self.home / ".claude" / "rule.md"
        # chezmoi keeps its state below HOME only without this variable
        env = {**self.env}
        env.pop("XDG_CONFIG_HOME", None)

        def agent_config():
            return subprocess.run(
                [*("bash", ROOT / "scripts/sbx/setup/sandbox/agent-config.sh"), source],
                check=False,
                capture_output=True,
                text=True,
                env=env,
            )

        # Shared folders that chezmoi never wrote wait for the seed
        self.assertEqual(agent_config().returncode, 0)
        self.assertFalse(rule.exists())

        subprocess.run(
            [*("chezmoi", "apply", "--source", source), "--destination", self.home],
            check=True,
            env=env,
        )
        # A new sandbox: the disk is new, and the state of chezmoi stays
        shutil.rmtree(fish)
        result = agent_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((fish / "example.fish").read_text(), "example\n")

        # A file that changed in a shared folder stays, and the new disk gets the others
        shutil.rmtree(fish)
        rule.write_text("changed\n")
        result = agent_config()
        self.assertEqual(result.returncode, 1)
        # chezmoi cannot ask, so it reports the file
        self.assertIn(".claude/rule.md", result.stderr)
        self.assertEqual(rule.read_text(), "changed\n")
        self.assertEqual((fish / "example.fish").read_text(), "example\n")

    def test_seed_creates_the_sandbox_without_the_agent_config(self):
        self.just("seed")

        calls = self.calls("sbx")
        self.assertEqual(calls[1][0], "create")
        # An apply before the seed would fill the folders, and the seed fills only an empty one
        self.assertFalse(
            any("agent-config.sh" in arg for call in calls for arg in call)
        )

    def test_seed_refuses_a_sandbox_from_before_the_git_mount(self):
        result = self.just("seed", STUB_LS=self.sandbox, STUB_INSPECT='{"mounts": {}}')

        self.assertEqual(result.returncode, 1)
        self.assertIn("The sandbox has no mount at ~/.config/git.", result.stderr)
        self.assertEqual(self.calls("docker"), [])

    def commit(self):
        """Make the project a repository with one commit, and return the id of that commit."""
        for args in (
            ["init", "--quiet", "--initial-branch", "main"],
            ["config", "user.name", "Example"],
            ["config", "user.email", "example@example.com"],
            ["add", "--all"],
            ["commit", "--quiet", "--allow-empty", "--message", "first"],
        ):
            self.git(*args)
        return self.git("rev-parse", "HEAD")

    def git(self, *args):
        return subprocess.run(
            ["git", "-C", str(self.project), *args],
            check=True,
            capture_output=True,
            text=True,
            env=self.env,
        ).stdout.strip()

    def test_cloud_create_takes_the_repository_to_the_new_sandbox_as_a_bundle(self):
        (self.project / ".gitattributes").write_text("*.bin filter=lfs\n")
        head = self.commit()
        # A ref that is no branch and no tag, as a tool keeps for a snapshot of the work tree
        self.git("update-ref", "refs/example/snapshot", head)
        (self.project / "draft").write_text("not in a commit\n")
        kept = self.home / "kept.bundle"

        result = self.just(
            *("cloud", "create", "task", "example"),
            SBX_CLOUD_IMAGE=CLOUD_IMAGE,
            SBX_CLOUD_TTL="2h",
            STUB_CLOUD_CP=str(kept),
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        create, cp, clone, config = self.calls("sbx")
        self.assertEqual(
            create,
            [
                *("--cloud", "create", "--name", "task", "--image-ref", CLOUD_IMAGE),
                *("--cpus", "4", "--memory", "8g", "--ttl", "2h"),
            ],
        )
        self.assertEqual(cp[:2] + cp[3:], ["--cloud", "cp", "task:/tmp/example.bundle"])
        self.assertEqual(clone[:5], ["--cloud", "exec", "task", "sh", "-c"])
        # The clone gets the git identity of the repository, and no Git LFS download
        self.assertEqual(
            clone[7:],
            [
                *("/tmp/example.bundle", "/home/agent/workspace/example"),
                *("-c", "lfs.fetchexclude=*", "-c", "user.name=Example"),
                *("-c", "user.email=example@example.com"),
            ],
        )
        # The bundle has HEAD, so the clone checks out the branch, and it has no other ref
        self.assertCountEqual(
            self.git("bundle", "list-heads", str(kept)).splitlines(),
            [f"{head} refs/heads/main", f"{head} HEAD"],
        )
        self.assertIn("changes that are not in a commit", result.stderr)
        self.assertIn("has Git LFS files", result.stderr)
        # After the repository, the agent config of the default URL
        self.assertEqual(config[:5], ["--cloud", "exec", "task", "sh", "-c"])
        self.assertIn("chezmoi apply", config[5])
        self.assertEqual(
            config[6:],
            [
                "sh",
                "https://github.com/hyperfocus1337/coding-agent-config.git",
                "/home/agent/coding-agent-config",
            ],
        )

    def test_cloud_create_without_a_config_url_applies_no_config(self):
        result = self.just(
            *("cloud", "create", "task"),
            SBX_CLOUD_IMAGE=CLOUD_IMAGE,
            SBX_CLOUD_CONFIG="",
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        (create,) = self.calls("sbx")
        self.assertEqual(create[:3], ["--cloud", "create", "--name"])

    def test_cloud_create_refuses_a_folder_outside_a_repository_before_the_create(
        self,
    ):
        result = self.just(
            "cloud", "create", "task", "example", SBX_CLOUD_IMAGE=CLOUD_IMAGE
        )

        self.assertEqual(result.returncode, 1)
        self.assertIn("example is not in a git repository.", result.stderr)
        self.assertEqual(self.calls("sbx"), [])

    def test_cloud_create_refuses_without_an_image_before_the_create(self):
        self.commit()

        result = self.just("cloud", "create", "task", "example")

        self.assertEqual(result.returncode, 1)
        self.assertIn("Set SBX_CLOUD_IMAGE in .env.", result.stderr)
        self.assertEqual(self.calls("sbx"), [])

    def test_cloud_image_pushes_the_template_after_the_size_check(self):
        self.assertEqual(self.just("cloud", "image").returncode, 1)
        self.assertEqual(self.calls("docker"), [])

        result = self.just("cloud", "image", SBX_CLOUD_IMAGE=CLOUD_IMAGE)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("The template is 0.00 GiB compressed.", result.stdout)
        agent, sbx, *rest = self.calls("docker")
        self.assertEqual(
            agent[-3:], ["--file", f"{self.root}/Dockerfile.agent", str(self.root)]
        )
        self.assertEqual(sbx[:3], ["build", "--build-arg", f"BASE_IMAGE={agent[4]}"])
        self.assertEqual(sbx[4], CLOUD_IMAGE)
        check = "docker.io/acme/example:size-check"
        self.assertEqual(
            rest,
            [
                ["tag", CLOUD_IMAGE, check],
                ["push", check],
                ["buildx", "imagetools", "inspect", "--raw", check],
                ["image", "rm", check],
                ["push", CLOUD_IMAGE],
            ],
        )

    def test_cloud_image_stops_above_the_size_limit_before_the_push(self):
        layers = [{"size": 2 * 1024**3}, {"size": 1024**3}]

        result = self.just(
            "cloud",
            "image",
            SBX_CLOUD_IMAGE=CLOUD_IMAGE,
            STUB_MANIFEST=json.dumps({"layers": layers}),
        )

        self.assertEqual(result.returncode, 1)
        self.assertIn(
            "The template is 3.00 GiB compressed, above 2.9 GiB", result.stderr
        )
        self.assertNotIn(["push", CLOUD_IMAGE], self.calls("docker"))

    def test_to_cloud_refuses_a_repository_without_a_commit_before_the_move(self):
        self.git("init", "--quiet")

        result = self.just("cloud", "move", "example")

        self.assertEqual(result.returncode, 1)
        self.assertIn("has no commit to take to the cloud.", result.stderr)
        self.assertEqual(self.calls("sbx"), [])

    def test_to_cloud_moves_the_sandbox_under_its_name_then_takes_the_repository(self):
        self.commit()

        result = self.just("cloud", "move", "example", SBX_NAME="work")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        move, cp, clone = self.calls("sbx")
        self.assertEqual(move, ["move", "work", "--to", "cloud", "--name", "work"])
        self.assertEqual(cp[3], "work:/tmp/example.bundle")
        self.assertEqual(clone[:3], ["--cloud", "exec", "work"])

    def test_cloud_fetch_brings_the_branches_and_head_back_as_remote_refs(self):
        head = self.commit()
        kept = self.home / "kept.bundle"
        self.just("cloud", "push", "task", "example", STUB_CLOUD_CP=str(kept))
        self.log.unlink()

        result = self.just("cloud", "fetch", "task", "example", STUB_CLOUD_CP=str(kept))

        self.assertEqual(result.returncode, 0, result.stderr)
        folder = "/home/agent/workspace/example"
        status, bundle, cp = self.calls("sbx")
        self.assertEqual(
            status,
            ["--cloud", "exec", "task", "git", "-C", folder, "status", "--porcelain"],
        )
        self.assertEqual(
            bundle,
            [
                *("--cloud", "exec", "task", "git", "-C", folder, "bundle", "create"),
                *("--quiet", "/tmp/example.bundle", "--branches", "HEAD"),
            ],
        )
        self.assertEqual(cp[:3], ["--cloud", "cp", "task:/tmp/example.bundle"])
        self.assertEqual(self.git("rev-parse", "refs/remotes/cloud-task/main"), head)
        # HEAD comes back too, for the commits of a clone with a detached HEAD
        self.assertEqual(self.git("rev-parse", "refs/remotes/cloud-task/HEAD"), head)
        # The fetch moves no branch of the repository on the Mac
        self.assertEqual(self.git("branch", "--format=%(refname:short)"), "main")


# --- Path tests ---
class PathsTests(unittest.TestCase):
    OLD = "/workspaces/groups/acme"
    NEW = "/Users/example/Repositories/acme"

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.state = Path(directory.name)

    def paths(self):
        return subprocess.run(
            [
                *(
                    "python3",
                    str(ROOT / "scripts" / "sbx" / "setup" / "host" / "paths.py"),
                ),
                *("--map", f"{self.OLD}={self.NEW}"),
                *(
                    f"/home/agent/{name}={self.state / name}"
                    for name in os.listdir(self.state)
                ),
            ],
            check=True,
            capture_output=True,
            text=True,
        ).stdout

    def test_claude_gets_the_project_folder_and_the_fields_but_keeps_the_message_text(
        self,
    ):
        projects = self.state / ".claude" / "projects"
        old = projects / "-workspaces-groups-acme-example"
        new = projects / "-Users-example-Repositories-acme-example"
        (old / "memory").mkdir(parents=True)
        (old / "memory" / "MEMORY.md").write_text("example\n")
        # Claude makes the new folder, with an empty memory folder, at its first start
        (new / "memory").mkdir(parents=True)
        text = json.dumps(
            'see /workspaces/groups/acme/example {"cwd":"/workspaces/groups/acme"}'
        )
        (old / "session.jsonl").write_text(
            f'{{"cwd":"{self.OLD}/example","message":{{"content":{text}}}}}\n'
        )
        os.utime(old / "session.jsonl", (1000, 1000))
        (self.state / ".claude" / ".claude.json").write_text(
            json.dumps(
                {
                    "projects": {f"{self.OLD}/example": {}, f"{self.OLD}-other": {}},
                    "githubRepoPaths": {"acme/example": [f"{self.OLD}/example"]},
                }
            )
        )

        self.paths()

        self.assertFalse(old.exists())
        self.assertEqual((new / "memory" / "MEMORY.md").read_text(), "example\n")
        self.assertEqual(
            (new / "session.jsonl").read_text(),
            f'{{"cwd":"{self.NEW}/example","message":{{"content":{text}}}}}\n',
        )
        self.assertEqual((new / "session.jsonl").stat().st_mtime, 1000)
        self.assertEqual(
            json.loads((self.state / ".claude" / ".claude.json").read_text()),
            {
                "projects": {f"{self.NEW}/example": {}, f"{self.OLD}-other": {}},
                "githubRepoPaths": {"acme/example": [f"{self.NEW}/example"]},
            },
        )
        self.assertIn("0 project folders, 0 files", self.paths())

    def test_codex_and_pi_get_the_settings_the_index_and_the_session_folder(self):
        codex = self.state / ".codex"
        codex.mkdir()
        (codex / "config.toml").write_text(f'[projects."{self.OLD}/example"]\n')
        with sqlite3.connect(codex / "state_5.sqlite") as connection:
            connection.execute("create table threads (id text, cwd text)")
            connection.executemany(
                "insert into threads values (?, ?)",
                [
                    ("a", f"{self.OLD}/example"),
                    ("b", self.OLD),
                    ("c", f"{self.OLD}-other"),
                ],
            )
        sessions = self.state / ".pi" / "agent" / "sessions"
        (sessions / "--workspaces-groups-acme-example--").mkdir(parents=True)
        (sessions / "--workspaces-groups-acme-example--" / "session.jsonl").write_text(
            f'{{"type":"session","cwd":"{self.OLD}/example"}}\n'
        )

        self.paths()

        self.assertEqual(
            (codex / "config.toml").read_text(), f'[projects."{self.NEW}/example"]\n'
        )
        with sqlite3.connect(codex / "state_5.sqlite") as connection:
            rows = connection.execute("select cwd from threads order by id").fetchall()
        self.assertEqual(
            rows, [(f"{self.NEW}/example",), (self.NEW,), (f"{self.OLD}-other",)]
        )
        session = (
            sessions / "--Users-example-Repositories-acme-example--" / "session.jsonl"
        )
        self.assertEqual(
            session.read_text(), f'{{"type":"session","cwd":"{self.NEW}/example"}}\n'
        )


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
