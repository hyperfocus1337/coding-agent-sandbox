#!/usr/bin/env python3
"""Run with python3 scripts/test/projects.py."""

# --- Contents ---
# Imports
# Docker stub
# Fixture tree
# Listing tests
# Resolve tests
# Add tests
# Source tests
# Rename tests
# Table tests
# Test entry point

# --- Imports ---
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

PROJECTS = Path(__file__).parents[1] / "projects"

# --- Docker stub ---
# Runs the `docker exec` command on the host, in a temporary tree in place of
# /workspaces. The walk that list.sh sends on stdin gets that tree written into it.
STUB = """#!/usr/bin/env python3
import os, subprocess, sys
args = sys.argv[2:]
while args[0].startswith("-"):
    args = args[2:] if args[0] in ("-u", "-w") else args[1:]
command, root = args[1:], os.environ["STUB_ROOT"]
if command == ["bash", "-s"]:
    script = sys.stdin.read().replace("/workspaces", root)
    sys.exit(subprocess.run(command, input=script, text=True).returncode)
sys.exit(subprocess.run(command, cwd=root).returncode)
"""

# --- Fixture tree ---
# Each path is made as a dir below the home dir. A path that ends in .git is a repo;
# `sub` has a .git file, as a submodule does.
DIRS = [
    "Repositories/acme/renovate/.git",
    "Repositories/acme/renovate/src",
    "Repositories/acme/renovate/sub/.git",
    "Repositories/example/appsec/juice-shop/juice-shop-secured/.git",
    "Repositories/example/notes",
    "Repositories/web/app/.git",
    "Repositories/web/node_modules/pkg/.git",
    "Repositories/web/.cache/hidden/.git",
    "Repositories/a/dup/.git",
    "Repositories/b/dup/.git",
    "Repositories/deep/a/b/c/.git",
    "Repositories/deep/a/b/d/e/.git",
    "Repositories/gitlab/gitlab/.git",
    "Repositories/gitlab/components/python/.git",
    "Repositories/home/nas/.git",
    "Repositories/vpn/wg/.git",
    ".local/share/chezmoi/.git",
    ".local/share/chezmoi/dot_config",
    "other/chezmoi",
    "notes",
]

GROUPS = ["acme", "example", "web", "a", "b", "deep", "gitlab"]
# In the override, not in the container: home is pending, gone is missing
PENDING = ["home", "gone"]

KEYS = [
    "a/dup",
    "acme/renovate",
    "b/dup",
    "chezmoi",
    "deep/a/b/c",
    "example/appsec/juice-shop/juice-shop-secured",
    "gitlab/components/python",
    "gitlab/gitlab",
    "notes",
    "web/app",
]

HEADER = """services:
  sandbox:
    volumes:
      - ../config/.gitconfig:/home/agent/.gitconfig:ro
"""


def mount(src, dest):
    return f"      - ${{HOME}}/{src}:/workspaces/{dest}:delegated\n"


class ProjectTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        # The scripts are copied, since lib.sh finds the override from where it lives
        self.scripts = root / "repo/scripts/projects"
        shutil.copytree(PROJECTS, self.scripts)
        self.override = root / "repo/.devcontainer/docker-compose.override.yml"
        self.override.parent.mkdir()
        self.home = root / "home"
        for path in DIRS:
            (self.home / path).mkdir(parents=True)
        submodule = self.home / "Repositories/acme/renovate/sub/.git"
        submodule.rmdir()
        submodule.write_text("gitdir: ../.git\n")

        workspaces = root / "workspaces"
        (workspaces / "groups/old").mkdir(parents=True)
        (workspaces / "projects").mkdir()
        lines = HEADER
        for group in GROUPS:
            (workspaces / "groups" / group).symlink_to(
                self.home / "Repositories" / group
            )
            lines += mount(f"Repositories/{group}", f"groups/{group}")
        for group in PENDING:
            lines += mount(f"Repositories/{group}", f"groups/{group}")
        for src in [".local/share/chezmoi", "notes"]:
            name = Path(src).name
            (workspaces / "projects" / name).symlink_to(self.home / src)
            lines += mount(src, f"projects/{name}")
        self.override.write_text(lines)

        bin_dir = root / "bin"
        bin_dir.mkdir()
        stub = bin_dir / "docker"
        stub.write_text(STUB)
        stub.chmod(0o755)
        self.env = {
            **os.environ,
            "HOME": str(self.home),
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "STUB_ROOT": str(workspaces),
        }

    def run_script(self, name, *args, container=True):
        return subprocess.run(
            [
                "bash",
                str(self.scripts / name),
                *(["sandbox"] if container else []),
                *args,
            ],
            check=False,
            capture_output=True,
            text=True,
            env=self.env,
        )

    def resolve(self, target, *cli):
        result = self.run_script("resolve.sh", target, *cli)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def add(self, *args):
        return self.run_script("add.sh", *args, container=False)

    def rename(self, old, new):
        return self.run_script("rename.sh", old, new, container=False)

    # --- Listing tests ---
    def test_lists_repo_keys_sorted(self):
        self.assertEqual(self.run_script("list.sh").stdout.splitlines(), KEYS)

    def test_lists_paths_below_workspaces(self):
        paths = self.run_script("list.sh", "--paths").stdout.splitlines()
        self.assertIn("groups/acme/renovate", paths)
        self.assertIn("projects/chezmoi", paths)

    # --- Resolve tests ---
    def test_bare_name(self):
        self.assertEqual(self.resolve("renovate"), "groups/acme/renovate")

    def test_group_and_name(self):
        self.assertEqual(self.resolve("acme/renovate"), "groups/acme/renovate")

    def test_host_path_keeps_subdir(self):
        self.assertEqual(
            self.resolve("/Users/me/Repositories/acme/renovate/src/"),
            "groups/acme/renovate/src",
        )

    def test_nested_repo(self):
        self.assertEqual(
            self.resolve("juice-shop/juice-shop-secured/src"),
            "groups/example/appsec/juice-shop/juice-shop-secured/src",
        )

    def test_longest_match_wins(self):
        self.assertEqual(
            self.resolve("gitlab/components/python"), "groups/gitlab/components/python"
        )
        self.assertEqual(self.resolve("gitlab/src"), "groups/gitlab/gitlab/src")

    def test_project_mount(self):
        self.assertEqual(
            self.resolve("/Users/me/.local/share/chezmoi"), "projects/chezmoi"
        )
        self.assertEqual(self.resolve("notes"), "projects/notes")

    def test_workspaces_root(self):
        self.assertEqual(self.resolve("."), ".")

    def test_ambiguous_name_lists_matches(self):
        result = self.run_script("resolve.sh", "dup")
        self.assertEqual(result.returncode, 1)
        self.assertIn("  a/dup\n  b/dup\n", result.stderr)
        self.assertEqual(self.resolve("b/dup"), "groups/b/dup")

    def test_unmounted_name_names_the_cli(self):
        result = self.run_script("resolve.sh", "missing", "cas")
        self.assertEqual(result.returncode, 1)
        self.assertIn("cas: 'missing' is not mounted", result.stderr)
        self.assertIn("cas add <path>", result.stderr)

    def test_dir_that_holds_repos(self):
        self.assertEqual(self.resolve("acme"), "groups/acme")
        self.assertEqual(self.resolve("/Users/me/Repositories/acme/"), "groups/acme")
        self.assertEqual(self.resolve("example/appsec"), "groups/example/appsec")
        # Only the start of a key: appsec is a dir in the middle of one
        self.assertEqual(self.run_script("resolve.sh", "appsec").returncode, 1)
        self.assertEqual(self.run_script("resolve.sh", "acme/missing").returncode, 1)

    def test_dir_in_a_group_that_is_no_repo(self):
        # A new dir with no .git yet: not a key, but it is there in the container
        (self.home / "Repositories/acme/new").mkdir()
        self.assertEqual(
            self.resolve("/Users/me/Repositories/acme/new"), "groups/acme/new"
        )
        self.assertEqual(self.resolve("acme/new/"), "groups/acme/new")
        # . and .. segments cannot climb out of the mount
        self.assertEqual(
            self.run_script("resolve.sh", "acme/new/../../..").returncode, 1
        )

    # --- Add tests ---
    def test_add_mounts_the_group(self):
        before = self.override.read_text()
        result = self.add("vpn/wg")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.override.read_text(), before + mount("Repositories/vpn", "groups/vpn")
        )

    def test_add_outside_the_tree_mounts_a_project(self):
        (self.home / "scratch").mkdir()
        self.assertEqual(self.add(str(self.home / "scratch")).returncode, 0)
        self.assertIn(mount("scratch", "projects/scratch"), self.override.read_text())

    def test_add_group_refuses_a_dir_outside_the_tree(self):
        (self.home / "scratch").mkdir()
        before = self.override.read_text()
        result = self.add("--group", str(self.home / "scratch"))
        self.assertEqual(result.returncode, 2)
        self.assertIn("mount", result.stderr)
        self.assertEqual(self.override.read_text(), before)
        result = self.add("--group", "vpn/wg")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(
            mount("Repositories/vpn", "groups/vpn"), self.override.read_text()
        )

    def test_add_project_mounts_one_repo_from_the_tree(self):
        result = self.add("--dry-run", "--project", "vpn/wg")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("as /workspaces/projects/wg", result.stdout)
        self.assertEqual(self.add("--project", "vpn/wg").returncode, 0)
        text = self.override.read_text()
        self.assertIn(mount("Repositories/vpn/wg", "projects/wg"), text)
        self.assertNotIn("groups/vpn", text)

    def test_add_project_refuses_an_org_dir_and_a_mounted_group(self):
        self.assertEqual(self.add("--project", "vpn").returncode, 2)
        # One path per repo: a repo in a mounted group is visible already
        self.assertEqual(self.add("--project", "acme/renovate").returncode, 3)

    def test_add_refuses_an_unknown_flag(self):
        self.assertEqual(self.add("--grop", "vpn").returncode, 2)

    def test_add_in_a_mounted_group_is_a_no_op(self):
        before = self.override.read_text()
        for path in [
            "acme",
            "acme/renovate",
            str(self.home / ".local/share/chezmoi/dot_config"),
        ]:
            result = self.add(path)
            self.assertEqual(result.returncode, 3, path)
            self.assertIn("already visible through /workspaces/", result.stdout)
        self.assertEqual(self.override.read_text(), before)

    def test_add_dry_run_changes_nothing(self):
        before = self.override.read_text()
        result = self.add("--dry-run", "vpn")
        self.assertEqual(result.returncode, 0)
        self.assertIn("would mount:", result.stdout)
        self.assertEqual(self.add("--dry-run", "acme").returncode, 3)
        self.assertEqual(self.override.read_text(), before)

    def test_add_refuses_a_second_project_of_the_same_name(self):
        self.assertEqual(self.add(str(self.home / "other/chezmoi")).returncode, 1)

    def test_add_refuses_the_whole_tree(self):
        self.assertEqual(self.add(str(self.home / "Repositories")).returncode, 2)

    # --- Source tests ---
    def test_source_of_a_repo_and_a_project(self):
        result = self.run_script("source.sh", "groups/acme/renovate", container=False)
        self.assertEqual(
            result.stdout.strip(), f"{self.home}/Repositories/acme/renovate"
        )
        result = self.run_script(
            "source.sh", "/workspaces/projects/chezmoi", container=False
        )
        self.assertEqual(result.stdout.strip(), f"{self.home}/.local/share/chezmoi")
        self.assertEqual(
            self.run_script("source.sh", "groups/vpn", container=False).returncode, 1
        )

    # --- Rename tests ---
    def test_rename_a_repo_moves_only_the_dir(self):
        before = self.override.read_text()
        result = self.rename("groups/acme/renovate", "renovate2")
        self.assertEqual(result.returncode, 4, result.stderr)
        self.assertTrue((self.home / "Repositories/acme/renovate2/.git").is_dir())
        self.assertEqual(self.override.read_text(), before)

    def test_rename_a_group_rewrites_the_mount(self):
        result = self.rename("groups/acme", "acme2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.home / "Repositories/acme2/renovate").is_dir())
        text = self.override.read_text()
        self.assertIn(mount("Repositories/acme2", "groups/acme2"), text)
        self.assertNotIn("groups/acme:", text)

    def test_rename_refuses_a_taken_name_or_a_path(self):
        self.assertEqual(self.rename("groups/acme", "web").returncode, 1)
        self.assertEqual(self.rename("groups/acme", "a/b").returncode, 2)
        self.assertTrue((self.home / "Repositories/acme").is_dir())

    # --- Table tests ---
    def test_table_states(self):
        rows = [
            line.split() for line in self.run_script("table.sh").stdout.splitlines()
        ]
        self.assertEqual(rows[0], ["KIND", "NAME", "STATE", "REPOS", "SOURCE"])
        self.assertIn(["group", "acme", "mounted", "1", "~/Repositories/acme"], rows)
        self.assertIn(
            ["group", "gitlab", "mounted", "2", "~/Repositories/gitlab"], rows
        )
        self.assertIn(["group", "home", "pending", "-", "~/Repositories/home"], rows)
        self.assertIn(["group", "gone", "missing", "-", "~/Repositories/gone"], rows)
        self.assertIn(["group", "old", "unlisted", "-", "-"], rows)
        self.assertIn(
            ["project", "chezmoi", "mounted", "1", "~/.local/share/chezmoi"], rows
        )

    def test_table_grouped(self):
        out = self.run_script("table.sh", "--group").stdout
        self.assertIn(
            "gitlab (group, mounted, repos: 2)  ~/Repositories/gitlab\n"
            "  gitlab/components/python\n  gitlab/gitlab\n",
            out,
        )


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
