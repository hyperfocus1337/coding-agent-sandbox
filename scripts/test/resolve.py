#!/usr/bin/env python3
"""Run with python3 scripts/test/resolve.py."""

# --- Contents ---
# Imports
# Docker stub
# Workspace tree
# Listing tests
# Resolve tests
# Test entry point

# --- Imports ---
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

PROJECTS = Path(__file__).parents[1] / "projects"

# --- Docker stub ---
# Runs the walk that list.sh sends on stdin with the host bash, on a temporary tree in
# place of /workspaces.
STUB = """#!/usr/bin/env python3
import os, subprocess, sys
script = sys.stdin.read().replace("/workspaces", os.environ["STUB_ROOT"])
sys.exit(subprocess.run(["bash", "-s"], input=script, text=True).returncode)
"""

# --- Workspace tree ---
# Each path is made as a dir. A path that ends in .git is a repo; `sub` has a .git file,
# as a submodule does.
DIRS = [
    "groups/mesa/renovate/.git",
    "groups/mesa/renovate/src",
    "groups/mesa/renovate/sub/.git",
    "groups/example/appsec/juice-shop/juice-shop-secured/.git",
    "groups/example/notes",
    "groups/web/app/.git",
    "groups/web/node_modules/pkg/.git",
    "groups/web/.cache/hidden/.git",
    "groups/a/dup/.git",
    "groups/b/dup/.git",
    "groups/deep/a/b/c/.git",
    "groups/gitlab/gitlab/.git",
    "groups/gitlab/components/python/.git",
    "groups/deep/a/b/d/e/.git",
    "projects/chezmoi/.git",
    "projects/notes",
]

KEYS = [
    "a/dup",
    "b/dup",
    "chezmoi",
    "deep/a/b/c",
    "example/appsec/juice-shop/juice-shop-secured",
    "gitlab/components/python",
    "gitlab/gitlab",
    "mesa/renovate",
    "notes",
    "web/app",
]


class ProjectTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        bin_dir = root / "bin"
        bin_dir.mkdir()
        stub = bin_dir / "docker"
        stub.write_text(STUB)
        stub.chmod(0o755)
        workspaces = root / "workspaces"
        for path in DIRS:
            (workspaces / path).mkdir(parents=True)
        (workspaces / "groups/mesa/renovate/sub/.git").rmdir()
        (workspaces / "groups/mesa/renovate/sub/.git").write_text("gitdir: ../.git\n")
        self.env = {
            **os.environ,
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "STUB_ROOT": str(workspaces),
        }

    def run_script(self, name, *args):
        return subprocess.run(
            ["bash", str(PROJECTS / name), "sandbox", *args],
            check=False,
            capture_output=True,
            text=True,
            env=self.env,
        )

    def resolve(self, target, *cli):
        result = self.run_script("resolve.sh", target, *cli)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    # --- Listing tests ---
    def test_lists_repo_keys_sorted(self):
        result = self.run_script("list.sh")
        self.assertEqual(result.stdout.splitlines(), sorted(KEYS))

    def test_lists_paths_below_workspaces(self):
        result = self.run_script("list.sh", "--paths")
        self.assertIn("groups/mesa/renovate", result.stdout.splitlines())
        self.assertIn("projects/chezmoi", result.stdout.splitlines())

    # --- Resolve tests ---
    def test_bare_name(self):
        self.assertEqual(self.resolve("renovate"), "groups/mesa/renovate")

    def test_group_and_name(self):
        self.assertEqual(self.resolve("mesa/renovate"), "groups/mesa/renovate")

    def test_host_path_keeps_subdir(self):
        self.assertEqual(
            self.resolve("/Users/me/Repositories/mesa/renovate/src/"),
            "groups/mesa/renovate/src",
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

    def test_dir_that_is_not_a_repo_is_not_a_project(self):
        self.assertEqual(self.run_script("resolve.sh", "mesa").returncode, 1)


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
