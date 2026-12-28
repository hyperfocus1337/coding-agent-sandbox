#!/usr/bin/env python3
"""Run with python3 scripts/test/projects.py."""

# --- Contents ---
# Imports
# Fixture tree
# Add tests
# Source tests
# Rename tests
# Test entry point

# --- Imports ---
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

PROJECTS = Path(__file__).parents[1] / "projects"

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
# In the mount list too: gone has no folder on the Mac
PENDING = ["home", "gone"]

HEADER = "# The folders that the sandbox mounts\n\n"


def mount(src):
    return f"- ${{HOME}}/{src}\n"


class ProjectTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        # The scripts are copied, since lib.sh finds the mount list from where it lives
        self.scripts = root / "repo/scripts/projects"
        shutil.copytree(PROJECTS, self.scripts)
        self.mounts = root / "repo/sbx/mounts.yml"
        self.mounts.parent.mkdir()
        self.home = root / "home"
        for path in DIRS:
            (self.home / path).mkdir(parents=True)
        submodule = self.home / "Repositories/acme/renovate/sub/.git"
        submodule.rmdir()
        submodule.write_text("gitdir: ../.git\n")

        lines = HEADER
        for group in GROUPS:
            lines += mount(f"Repositories/{group}")
        for group in PENDING:
            lines += mount(f"Repositories/{group}")
        for src in [".local/share/chezmoi", "notes"]:
            lines += mount(src)
        self.mounts.write_text(lines)

        self.env = {**os.environ, "HOME": str(self.home)}

    def run_script(self, name, *args):
        return subprocess.run(
            ["bash", str(self.scripts / name), *args],
            check=False,
            capture_output=True,
            text=True,
            env=self.env,
        )

    def add(self, *args):
        return self.run_script("add.sh", *args)

    def rename(self, old, new):
        return self.run_script("rename.sh", old, new)

    # --- Add tests ---
    def test_add_mounts_the_group(self):
        before = self.mounts.read_text()
        result = self.add("vpn/wg")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.mounts.read_text(), before + mount("Repositories/vpn"))

    def test_add_outside_the_tree_mounts_a_project(self):
        (self.home / "scratch").mkdir()
        self.assertEqual(self.add(str(self.home / "scratch")).returncode, 0)
        self.assertIn(mount("scratch"), self.mounts.read_text())

    def test_add_group_refuses_a_dir_outside_the_tree(self):
        (self.home / "scratch").mkdir()
        before = self.mounts.read_text()
        result = self.add("--group", str(self.home / "scratch"))
        self.assertEqual(result.returncode, 2)
        self.assertIn("mount", result.stderr)
        self.assertEqual(self.mounts.read_text(), before)
        result = self.add("--group", "vpn/wg")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(mount("Repositories/vpn"), self.mounts.read_text())

    def test_add_project_mounts_one_repo_from_the_tree(self):
        result = self.add("--dry-run", "--project", "vpn/wg")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("as projects/wg", result.stdout)
        self.assertEqual(self.add("--project", "vpn/wg").returncode, 0)
        text = self.mounts.read_text()
        self.assertIn(mount("Repositories/vpn/wg"), text)
        self.assertNotIn(mount("Repositories/vpn"), text)

    def test_add_project_refuses_an_org_dir_and_a_mounted_group(self):
        self.assertEqual(self.add("--project", "vpn").returncode, 2)
        # One path per repo: a repo in a mounted group is visible already
        self.assertEqual(self.add("--project", "acme/renovate").returncode, 3)

    def test_add_refuses_an_unknown_flag(self):
        self.assertEqual(self.add("--grop", "vpn").returncode, 2)

    def test_add_in_a_mounted_group_is_a_no_op(self):
        before = self.mounts.read_text()
        for path in [
            "acme",
            "acme/renovate",
            str(self.home / ".local/share/chezmoi/dot_config"),
        ]:
            result = self.add(path)
            self.assertEqual(result.returncode, 3, path)
            self.assertIn("already visible through ", result.stdout)
        self.assertEqual(self.mounts.read_text(), before)

    def test_add_dry_run_changes_nothing(self):
        before = self.mounts.read_text()
        result = self.add("--dry-run", "vpn")
        self.assertEqual(result.returncode, 0)
        self.assertIn("would mount:", result.stdout)
        self.assertEqual(self.add("--dry-run", "acme").returncode, 3)
        self.assertEqual(self.mounts.read_text(), before)

    def test_add_refuses_a_second_project_of_the_same_name(self):
        self.assertEqual(self.add(str(self.home / "other/chezmoi")).returncode, 1)

    def test_add_refuses_the_whole_tree(self):
        self.assertEqual(self.add(str(self.home / "Repositories")).returncode, 2)

    # --- Source tests ---
    def test_an_older_line_with_a_second_path_still_works(self):
        old = "      - ${HOME}/Repositories/acme:/workspaces/groups/acme:delegated\n"
        self.mounts.write_text("services:\n  sandbox:\n    volumes:\n" + old)
        result = self.run_script("source.sh", "groups/acme/renovate")
        self.assertEqual(
            result.stdout.strip(), f"{self.home}/Repositories/acme/renovate"
        )
        self.assertEqual(self.add("acme").returncode, 3)
        self.assertEqual(self.rename("groups/acme", "acme2").returncode, 0)
        self.assertIn(mount("Repositories/acme2"), self.mounts.read_text())

    def test_source_of_a_repo_and_a_project(self):
        result = self.run_script("source.sh", "groups/acme/renovate")
        self.assertEqual(
            result.stdout.strip(), f"{self.home}/Repositories/acme/renovate"
        )
        result = self.run_script("source.sh", "projects/chezmoi")
        self.assertEqual(result.stdout.strip(), f"{self.home}/.local/share/chezmoi")
        self.assertEqual(self.run_script("source.sh", "groups/vpn").returncode, 1)

    # --- Rename tests ---
    def test_rename_a_repo_moves_only_the_dir(self):
        before = self.mounts.read_text()
        result = self.rename("groups/acme/renovate", "renovate2")
        self.assertEqual(result.returncode, 4, result.stderr)
        self.assertTrue((self.home / "Repositories/acme/renovate2/.git").is_dir())
        self.assertEqual(self.mounts.read_text(), before)

    def test_rename_a_group_rewrites_the_mount(self):
        result = self.rename("groups/acme", "acme2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.home / "Repositories/acme2/renovate").is_dir())
        text = self.mounts.read_text()
        self.assertIn(mount("Repositories/acme2"), text)
        self.assertNotIn(mount("Repositories/acme"), text)

    def test_rename_refuses_a_taken_name_or_a_path(self):
        self.assertEqual(self.rename("groups/acme", "web").returncode, 1)
        self.assertEqual(self.rename("groups/acme", "a/b").returncode, 2)
        self.assertTrue((self.home / "Repositories/acme").is_dir())


# --- Test entry point ---
if __name__ == "__main__":
    unittest.main()
