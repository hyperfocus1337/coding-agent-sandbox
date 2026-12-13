#!/usr/bin/env python3
"""Change the /workspaces paths in a copy of the agent state to the paths of the Mac.

Usage: paths.py --map <old>=<new>... <sandbox path>=<folder>...

The devcontainer mounts a project below /workspaces, and the sandbox mounts it at its path on
the Mac. An agent finds the sessions and the settings of a project by its path, so the state
that the seed copies from the devcontainer names paths that the sandbox does not have. This
changes them in the copy. <old> is a mount path of the devcontainer, and <new> is its folder on
the Mac. <folder> is the folder on the Mac with the copy of <sandbox path>, such as
/home/agent/.claude. A <sandbox path> of another tool than Claude, Codex, Pi and Oh My Pi is
skipped.

What changes:
  - The folder that an agent names after the path of a project. Where the new folder is there
    already, it gets the entries of the old one.
  - The fields that name the working directory or the project of a session, in the transcripts
    and in the prompt history.
  - The project paths in the settings, and in the SQLite index of Codex and Oh My Pi.
What stays: the text of the messages, the tool calls with their results, and the file backups.
A changed file keeps its modification time, because the agents sort the sessions on it.

A second run changes nothing. Run while no agent uses the folders.

Run via: just sbx seed
"""

# --- Contents ---
# Imports
# Agents
# Project folders
# Files
# SQLite tables
# Command-line entry point

# --- Imports ---
import argparse
import contextlib
import os
import re
import shutil
import sqlite3
import sys
from collections.abc import Callable
from pathlib import Path
from typing import NamedTuple


# --- Agents ---
# The start of the name of a project folder. Claude writes "-" for each character that is not a
# letter or a digit. Pi and Oh My Pi write "-" for "/" and ":", between "--" and "--". Each name
# loses the "/", so a folder below a project and a project with a longer name look the same. A
# project mount with the name of another one plus "-<text>" can thus get the wrong folder.
def claude_name(path: str) -> str:
    return re.sub(r"[^A-Za-z0-9]", "-", path)


def pi_name(path: str) -> str:
    return "--" + re.sub(r"[/:]", "-", path.lstrip("/"))


class Agent(NamedTuple):
    # The folder with one folder for each project, and the start of the name of such a folder
    projects: str | None = None
    name: Callable[[str], str] | None = None
    # Transcripts and prompt history: only the fields of FIELDS change
    fields: tuple[str, ...] = ()
    # Settings: each string that starts with a path changes
    strings: tuple[str, ...] = ()
    # Glob of a database, table, column
    tables: tuple[tuple[str, str, str], ...] = ()


# By the name of the state folder in the home of the sandbox
AGENTS = {
    ".claude": Agent(
        projects="projects",
        name=claude_name,
        fields=("projects", "jobs", "sessions", "history.jsonl"),
        strings=(".claude.json", "plugins/installed_plugins.json"),
    ),
    ".codex": Agent(
        fields=("sessions", "archived_sessions"),
        strings=("config.toml",),
        tables=(("state_*.sqlite", "threads", "cwd"),),
    ),
    ".pi": Agent(projects="agent/sessions", name=pi_name, fields=("agent/sessions",)),
    ".omp": Agent(
        projects="agent/sessions",
        name=pi_name,
        fields=("agent/sessions",),
        tables=(
            ("agent/history.db", "history", "cwd"),
            ("agent/history.db", "session_recaps", "cwd"),
        ),
    ),
}

# The fields that name the working directory or the project of a session
FIELDS = ("cwd", "original_cwd", "workingDirectory", "project", "projectPath")


# --- Project folders ---
def move(source: Path, target: Path) -> None:
    """Rename source to target. Where target is there, move the entries of source into it."""
    if not target.exists():
        source.rename(target)
        return
    for entry in sorted(source.iterdir()):
        to = target / entry.name
        if entry.is_dir() and to.is_dir() and not entry.is_symlink():
            move(entry, to)
        elif to.exists():
            print(f"Kept {entry}: {to} is there already.", file=sys.stderr)
        else:
            entry.rename(to)
    if not any(source.iterdir()):
        source.rmdir()


def change_folders(
    folder: Path, name: Callable[[str], str], maps: list[tuple[str, str]]
) -> int:
    count = 0
    for entry in sorted(folder.iterdir()):
        for old, new in maps:
            rest = entry.name[len(name(old)) :]
            if (
                entry.is_dir()
                and entry.name.startswith(name(old))
                and rest[:1] in ("", "-")
            ):
                move(entry, folder / (name(new) + rest))
                count += 1
                break
    return count


# --- Files ---
# Both patterns match on the bytes of the file, so the file is not written again as other JSON.
# The quote before a match has no backslash: a path in the text of a message, where each quote
# has one, does not match. Such text can be a thinking block with a signature, which the model
# provider refuses after a change.
def pattern(maps: list[tuple[str, str]], fields: bool) -> re.Pattern[bytes]:
    olds = "|".join(re.escape(old) for old, _ in maps)
    start = rf'"(?:{"|".join(FIELDS)})"\s*:\s*"' if fields else '"'
    return re.compile(rf'(?<!\\)({start})({olds})(?=["/])'.encode())


def change_file(path: Path, found: re.Pattern[bytes], news: dict[bytes, bytes]) -> bool:
    data, count = found.subn(
        lambda match: match.group(1) + news[match.group(2)], path.read_bytes()
    )
    if not count:
        return False
    stat = path.stat()
    temporary = path.with_name(path.name + ".paths")
    temporary.write_bytes(data)
    shutil.copymode(path, temporary)
    os.replace(temporary, path)
    os.utime(path, ns=(stat.st_atime_ns, stat.st_mtime_ns))
    return True


def files(path: Path) -> list[Path]:
    """The JSON files below path, or path itself. Not the saved output of a tool call.

    A .jsonl.record file is the log of model calls that a Claude plugin keeps for a session.
    """
    if not path.is_dir():
        return [path] if path.is_file() else []
    return [
        Path(folder) / name
        for folder, _, names in os.walk(path)
        if "tool-results" not in Path(folder).parts
        for name in names
        if name.endswith((".jsonl", ".json", ".record"))
    ]


# --- SQLite tables ---
def change_table(
    database: Path, table: str, column: str, maps: list[tuple[str, str]]
) -> int:
    count = 0
    try:
        with contextlib.closing(sqlite3.connect(database)) as connection, connection:
            columns = [
                row[1] for row in connection.execute(f'pragma table_info("{table}")')
            ]
            for old, new in maps if column in columns else []:
                count += connection.execute(
                    f'update "{table}" set "{column}" = ?1 || substr("{column}", ?2)'
                    f' where "{column}" = ?3 or substr("{column}", 1, ?2) = ?3 || \'/\'',
                    (new, len(old) + 1, old),
                ).rowcount
    except sqlite3.Error as error:
        print(f"Skipped {table} in {database}: {error}", file=sys.stderr)
    return count


# --- Command-line entry point ---
def main() -> None:
    parser = argparse.ArgumentParser(
        usage="%(prog)s --map <old>=<new>... <sandbox path>=<folder>..."
    )
    parser.add_argument("--map", action="append", default=[])
    parser.add_argument("state", nargs="*")
    arguments = parser.parse_args()
    # The longest path first, so a mount below another mount wins
    maps = sorted(
        (tuple(item.split("=", 1)) for item in arguments.map),
        key=lambda item: -len(item[0]),
    )
    if not maps:
        return
    news = {old.encode(): new.encode() for old, new in maps}
    for state in arguments.state:
        path, folder = state.split("=", 1)
        agent = AGENTS.get(Path(path).name)
        root = Path(folder)
        if agent is None or not root.is_dir():
            continue
        folders = 0
        if agent.projects and agent.name and (root / agent.projects).is_dir():
            folders = change_folders(root / agent.projects, agent.name, maps)
        changed = 0
        for fields, names in ((True, agent.fields), (False, agent.strings)):
            found = pattern(maps, fields)
            for name in names:
                changed += sum(
                    change_file(file, found, news) for file in files(root / name)
                )
        rows = sum(
            change_table(database, table, column, maps)
            for glob, table, column in agent.tables
            for database in sorted(root.glob(glob))
        )
        print(
            f"Changed the paths in the copy of {path}: {folders} project folders,"
            f" {changed} files, {rows} database rows."
        )


if __name__ == "__main__":
    main()
