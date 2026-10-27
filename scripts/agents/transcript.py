#!/usr/bin/env python3
"""Copy an agent session transcript between the host and the container, through /tmp.

Usage: transcript.py <container> <pattern>
       transcript.py --list <pattern> [titles-json]

Searches the Claude, Codex, Pi and Oh My Pi transcripts on the host and in the container
for <pattern>, a fixed string such as a session id or a commit hash. Live cmux surface
and workspace titles are also searched through native host hooks and the Pi sandbox
bridge. Closed sessions have no title history. You pick one match
with fzf, and it is copied to /tmp/copied-sessions/<name>/ on the other side, so an
agent there can read it. The transcript is main-session.jsonl in that folder, next to the
subagent transcripts and tool output the session keeps. The message that says where it
went is also put on the macOS clipboard, ready to paste into that agent.

--list is the half that runs on each side: it prints one JSON object per matching
session. The container gets it as -c text, so this file needs no mount there.

Run from the repository root via: just transcript <pattern>
"""

# --- Contents ---
# Imports
# Session stores
# Listing (runs on each side)
# Picking and copying (runs on the host)
# Command-line entry point

# --- Imports ---
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

# --- Session stores ---
# Each agent keeps one .jsonl per session under these roots, relative to $HOME. Claude
# and Oh My Pi keep more files in a folder named after the session file.
ROOTS = [
    ("claude", ".claude/projects"),
    ("codex", ".codex/sessions"),
    ("codex", ".codex/archived_sessions"),
    ("pi", ".pi/agent/sessions"),
    ("omp", ".omp/agent/sessions"),
]

# The record types that carry a session title, in the order they win: a /rename beats
# the title Claude wrote. Pi writes session_info for its /name, Oh My Pi keeps a title
# record at the top of the file and appends title_change.
TITLES = {
    "custom-title": "customTitle",
    "ai-title": "aiTitle",
    "session_info": "name",
    "title": "title",
    "title_change": "title",
}

# Claude and Codex keep each submitted prompt in a history file with its session id.
# That gives the first prompt without filtering caveats and AGENTS.md text out of the
# transcript. Pi and Oh My Pi have none, so their first user message is read instead.
HISTORY = {
    "claude": (".claude/history.jsonl", "sessionId", "display"),
    "codex": (".codex/history.jsonl", "session_id", "text"),
}

UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")


# --- Listing (runs on each side) ---
def records(path, markers):
    """The JSON records of a transcript whose line holds one of markers().

    markers is called per line, so a caller can stop looking for what it has found.
    Most lines of a long transcript then cost one substring test and no JSON parse.
    """
    with path.open(errors="replace") as f:
        for line in f:
            if any(m in line for m in markers()):
                try:
                    record = json.loads(line)
                except ValueError:
                    continue
                if isinstance(record, dict):
                    yield record


def describe(agent, path):
    """The cwd, title and first user prompt in one transcript. Each can be None."""
    cwd = prompt = None
    titles = {}

    def markers():
        found = [f'"type":"{t}"' for t in TITLES]
        if cwd is None:
            found.append('"cwd"')
        if prompt is None and agent in ("pi", "omp"):
            found.append('"role":"user"')
        return found

    for r in records(path, markers):
        kind = r.get("type")
        payload = r.get("payload") if isinstance(r.get("payload"), dict) else {}
        if cwd is None:
            cwd = r.get("cwd") or payload.get("cwd")
        if kind in TITLES:
            # The last one wins, and Pi clears its name with an empty one
            titles[kind] = r.get(TITLES[kind]) or ""
        message = r.get("message")
        if (
            prompt is None
            and kind == "message"
            and isinstance(message, dict)
            and message.get("role") == "user"
        ):
            content = message.get("content")
            texts = (
                [c.get("text", "") for c in content if isinstance(c, dict)]
                if isinstance(content, list)
                else [content]
            )
            prompt = next((t for t in texts if isinstance(t, str) and t.strip()), None)
    title = next((titles[t] for t in TITLES if titles.get(t)), None)
    return cwd, title, prompt


def first_prompts(home, agent, ids):
    """The first prompt of each of ids, from the agent's history file."""
    if agent not in HISTORY or not ids:
        return {}
    file, key, text = HISTORY[agent]
    found = {}
    try:
        lines = (home / file).read_text(errors="replace").splitlines()
    except OSError:
        return {}
    for line in lines:
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if isinstance(r, dict) and r.get(key) in ids and r[key] not in found:
            found[r[key]] = r.get(text)
    return found


def codex_titles(home):
    """Codex keeps thread names in an index next to its sessions, the last one wins."""
    found = {}
    try:
        lines = (
            (home / ".codex/session_index.jsonl")
            .read_text(errors="replace")
            .splitlines()
        )
    except OSError:
        return {}
    for line in lines:
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if isinstance(r, dict) and r.get("thread_name"):
            found[r.get("id")] = r["thread_name"]
    return found


def one_line(text, width):
    return " ".join(str(text or "").split())[:width]


def slug(text):
    return (
        re.sub(r"[^a-z0-9]+", "-", str(text or "").lower()).strip("-")[:50].strip("-")
    )


def companions(agent, path):
    """What the folder next to a session file holds, and the subagent files to rename.

    The first is (folder, count) pairs for the summary the copy prints. Claude keeps
    subagents/ and tool-results/ there. Oh My Pi keeps the logs of its shell commands,
    which the copy puts in tool-output/, so they do not read as subagents. Codex and Pi
    keep nothing.

    The second is old and new names, in pairs: each Claude subagent file gets what its
    .meta.json says the subagent did. The name keeps the agent id at the start, which is
    how the main transcript refers to it.
    """
    folder = path.with_name(path.name.removesuffix(".jsonl"))
    if not folder.is_dir():
        return [], []
    if agent == "omp":
        logs = sum(1 for f in folder.rglob("*") if f.is_file())
        return ([("tool-output/", logs)] if logs else []), []
    # A folder counts its files, subagents/ only the transcripts, not their .meta.json.
    # Empty folders are left out of the summary.
    contents = []
    for entry in sorted(folder.iterdir()):
        if entry.is_file():
            contents.append((entry.name, 0))
        elif count := sum(
            1
            for f in entry.rglob("*.jsonl" if entry.name == "subagents" else "*")
            if f.is_file()
        ):
            contents.append((f"{entry.name}/", count))
    renames = []
    for meta in sorted((folder / "subagents").glob("*.meta.json")):
        try:
            about = json.loads(meta.read_text())
        except (OSError, ValueError):
            continue
        label = (
            slug(f"{about.get('agentType', '')} {about.get('description', '')}")
            if isinstance(about, dict)
            else ""
        )
        stem = meta.name.removesuffix(".meta.json")
        for suffix in (".jsonl", ".meta.json"):
            if label and (meta.parent / f"{stem}{suffix}").is_file():
                renames += [f"{stem}{suffix}", f"{stem}-{label}{suffix}"]
    return contents, renames


def matches(home, pattern, titles=None):
    """Sessions matching transcript contents or a live cmux title."""
    titles = titles or {}
    sessions = {}
    for agent, root in ROOTS:
        if not (home / root).is_dir():
            continue
        # cmux titles are not written into the transcript. Resolve them by exact ID.
        named = titles.get(agent, {})
        if named:
            for path in (home / root).rglob("*.jsonl"):
                sid = (UUID.findall(path.name) or [path.stem])[-1]
                if sid in named:
                    sessions[path] = agent
        # --no-ignore: an ignore file above $HOME must not hide transcripts
        out = subprocess.run(
            [
                "rg",
                "-l",
                "-F",
                "--no-ignore",
                "--glob",
                "*.jsonl",
                "--",
                pattern,
                str(home / root),
            ],
            capture_output=True,
            text=True,
            check=False,
        ).stdout
        for line in out.splitlines():
            path = Path(line)
            # A hit in a subagent transcript is a hit in the session that started it
            parent = next(
                (p for p in path.parents if (p.parent / f"{p.name}.jsonl").is_file()),
                None,
            )
            if parent is not None and (home / root) in parent.parents:
                path = parent.parent / f"{parent.name}.jsonl"
            sessions[path] = agent

    ids = {path: (UUID.findall(path.name) or [path.stem])[-1] for path in sessions}
    codex = codex_titles(home) if "codex" in sessions.values() else {}
    prompts = {}
    for agent in HISTORY:
        prompts.update(
            first_prompts(
                home, agent, {ids[p] for p, a in sessions.items() if a == agent}
            )
        )

    rows = []
    for path, agent in sessions.items():
        sid = ids[path]
        cwd, title, prompt = describe(agent, path)
        title = titles.get(agent, {}).get(sid) or title or codex.get(sid)
        prompt = prompts.get(sid) or prompt
        project = Path(cwd).name if isinstance(cwd, str) else ""
        about = title or prompt or project
        mtime = path.stat().st_mtime
        contents, renames = companions(agent, path)
        # The name ends in the last 8 characters of the id: Codex, Pi and Oh My Pi ids
        # start with a timestamp, so two sessions started in one minute share the first 8
        rows.append(
            {
                "agent": agent,
                "path": str(path),
                "project": project,
                "about": one_line(about, 60),
                "prompt": one_line(prompt, 500),
                "mtime": mtime,
                "modified": time.strftime("%Y-%m-%d %H:%M", time.localtime(mtime)),
                "name": f"{agent}-{slug(about) or 'session'}-{sid[-8:]}",
                "contents": contents,
                "renames": renames,
            }
        )
    return rows


# --- Picking and copying (runs on the host) ---
def on(side, container, script, *args, stdin=None, stdout=None):
    """Run a sh script on the host or as user in the container, with args as $1, $2..."""
    argv = ["sh", "-c", script, "sh", *args]
    if side == "container":
        # -i only with a pipe to read: docker exec -i also reads the terminal, and would
        # take the answer meant for the overwrite question
        argv = [
            "docker",
            "exec",
            *(["-i"] if stdin else []),
            "-u",
            "user",
            container,
            *argv,
        ]
    return subprocess.Popen(argv, stdin=stdin or subprocess.DEVNULL, stdout=stdout)


def run(side, container, script, *args):
    return on(side, container, script, *args).wait()


def stream(
    src_side, dest_side, container, src_script, src_args, dest_script, dest_args
):
    """Pipe the output of src_script on one side into dest_script on the other."""
    src = on(src_side, container, src_script, *src_args, stdout=subprocess.PIPE)
    dest = on(dest_side, container, dest_script, *dest_args, stdin=src.stdout)
    src.stdout.close()
    if dest.wait() or src.wait():
        sys.exit(f"transcript: copy to {dest_side}:{dest_args[0]} failed")


def pick(rows):
    """The row the user picks in fzf, or the only row. None when fzf is cancelled."""
    if len(rows) == 1:
        return rows[0]
    lines = [
        "\t".join(
            [
                str(i),
                f"{r['side']:<9} {r['agent']:<6} {r['modified']}  {r['project'][:24]:<24} {r['about']}",
                r["path"],
                r["prompt"],
            ]
        )
        for i, r in enumerate(rows)
    ]
    chosen = subprocess.run(
        [
            "fzf",
            "--delimiter=\t",
            "--with-nth=2",
            "--no-sort",
            "--layout=reverse",
            "--height=50%",
            "--header=Pick the session to copy to /tmp on the other side",
            "--preview=printf '%s\\n\\n%s\\n' {3} {4}",
            "--preview-window=down,5,wrap",
        ],
        input="\n".join(lines),
        stdout=subprocess.PIPE,
        text=True,
        check=False,
    ).stdout
    return rows[int(chosen.split("\t", 1)[0])] if chosen else None


def copy(row, container):
    """Copy the session into its own folder on the other side, and return what to paste."""
    src_side = row["side"]
    dest_side = "container" if src_side == "host" else "host"
    src, dest = row["path"], f"/tmp/copied-sessions/{row['name']}"

    # The folder is replaced as a whole, so files of an older copy do not mix in
    if run(dest_side, container, 'test -e "$1"', dest) == 0:
        try:
            answer = input(f"{dest_side}:{dest}/ already exists. Overwrite it? [y/N] ")
        except EOFError:
            answer = ""
        if answer.strip().lower() not in ("y", "yes"):
            sys.exit("transcript: not copied")
        run(dest_side, container, 'rm -rf "$1"', dest)

    stream(
        src_side,
        dest_side,
        container,
        'cat "$1"',
        [src],
        'mkdir -p "$1" && cat > "$1/main-session.jsonl"',
        [dest],
    )
    if row["contents"]:
        # COPYFILE_DISABLE and --no-xattrs keep the macOS metadata out of the archive,
        # which GNU tar in the container warns about
        stream(
            src_side,
            dest_side,
            container,
            'COPYFILE_DISABLE=1 tar --no-xattrs -C "$1" -cf - . 2>/dev/null || tar -C "$1" -cf - .',
            [src.removesuffix(".jsonl")],
            'mkdir -p "$1" && tar -C "$1" -xf -',
            [f"{dest}/tool-output" if row["agent"] == "omp" else dest],
        )
    if row["renames"]:
        run(
            dest_side,
            container,
            'cd "$1" && shift && while [ $# -gt 1 ]; do mv -- "$1" "$2"; shift 2; done',
            f"{dest}/subagents",
            *row["renames"],
        )
    listing = ", ".join(
        ["main-session.jsonl"]
        + [f"{name} ({count})" if count else name for name, count in row["contents"]]
    )
    return f"copied to {dest_side}:{dest}/\n  {listing}"


def cmux_titles(home, container, pattern):
    """Matching live titles, joined to session IDs without copying transcript paths."""
    found = {"host": {}, "container": {}}
    try:
        tree = json.loads(
            subprocess.run(
                ["cmux", "--json", "--id-format", "uuids", "tree", "--all"],
                capture_output=True,
                text=True,
                check=True,
                timeout=5,
            ).stdout
        )
        surfaces = {}
        for window in tree["windows"]:
            for workspace in window["workspaces"]:
                for pane in workspace["panes"]:
                    for surface in pane["surfaces"]:
                        names = [surface.get("title"), workspace.get("title")]
                        title = next(
                            (t for t in names if isinstance(t, str) and pattern in t),
                            None,
                        )
                        if title:
                            surfaces[str(surface["id"]).lower()] = title
    except (
        OSError,
        ValueError,
        KeyError,
        TypeError,
        AttributeError,
        subprocess.SubprocessError,
    ):
        # cmux is optional; content search must also work outside cmux.
        return found

    def load(path):
        try:
            value = json.loads(path.read_text())
            return value if isinstance(value, dict) else {}
        except (OSError, ValueError):
            return {}

    def add(side, agent, sid, surface):
        if not isinstance(sid, str) or not UUID.fullmatch(sid):
            return
        title = surfaces.get(str(surface).lower())
        if title:
            found[side].setdefault(agent, {})[sid] = title

    # Native cmux hooks map host agents to their current surfaces.
    registry = Path(
        os.environ.get("CMUX_AGENT_HOOK_STATE_DIR") or home / ".cmuxterm"
    ).expanduser()
    for agent in ("claude", "codex", "pi", "omp"):
        file = registry / f"{agent}-hook-sessions.json"
        if agent == "claude" and os.environ.get("CMUX_CLAUDE_HOOK_STATE_PATH"):
            file = Path(os.environ["CMUX_CLAUDE_HOOK_STATE_PATH"]).expanduser()
        store = load(file)
        sessions = store.get("sessions", {})
        active = store.get("activeSessionsBySurface", {})
        if isinstance(sessions, dict) and isinstance(active, dict):
            for surface, owner in active.items():
                sid = owner.get("sessionId") if isinstance(owner, dict) else None
                record = sessions.get(sid) if isinstance(sid, str) else None
                if (
                    isinstance(record, dict)
                    and str(record.get("surfaceId")).lower() == surface.lower()
                ):
                    add("host", agent, sid, surface)

    # The sandbox bridge supplies container identity and expires records after 60s.
    state = Path(os.environ.get("XDG_STATE_HOME") or home / ".local/state")
    now = time.time()
    for file in (state / "agent-cmux").glob("*.json"):
        record = load(file)
        expires = record.get("expires_at")
        if (
            record.get("source") == container
            and type(expires) in (int, float)
            and now < expires <= now + 60
        ):
            add("container", "pi", record.get("session_id"), record.get("surface_id"))
    return found


def main(container, pattern):
    titles = cmux_titles(Path.home(), container, pattern)
    rows = [dict(r, side="host") for r in matches(Path.home(), pattern, titles["host"])]
    listed = subprocess.run(
        [
            "docker",
            "exec",
            "-u",
            "user",
            container,
            "python3",
            "-c",
            Path(__file__).read_text(),
            "--list",
            pattern,
            json.dumps(titles["container"]),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if listed.returncode:
        print(
            f"transcript: could not search {container}, showing host sessions only",
            file=sys.stderr,
        )
    else:
        rows += [
            dict(json.loads(line), side="container")
            for line in listed.stdout.splitlines()
        ]
    if not rows:
        sys.exit(
            f"transcript: no session on the host or in {container} holds {pattern!r}"
        )
    rows.sort(key=lambda r: r["mtime"], reverse=True)
    row = pick(rows)
    if row is None:
        return
    message = copy(row, container)
    print(message)
    # shortcut: pbcopy is macOS only; on a Linux host the message is only printed
    if (
        shutil.which("pbcopy")
        and subprocess.run(["pbcopy"], input=message, text=True, check=False).returncode
        == 0
    ):
        print("Copied this message to the clipboard.")


# --- Command-line entry point ---
if __name__ == "__main__":
    if len(sys.argv) != 3 and not (len(sys.argv) == 4 and sys.argv[1] == "--list"):
        sys.exit(
            "usage: transcript.py <container> <pattern> | transcript.py --list <pattern> [titles-json]"
        )
    if not sys.argv[2]:
        sys.exit("transcript: the pattern is empty, and would match every session")
    if sys.argv[1] == "--list":
        titles = json.loads(sys.argv[3]) if len(sys.argv) == 4 else {}
        for row in matches(Path.home(), sys.argv[2], titles):
            print(json.dumps(row))
    else:
        main(*sys.argv[1:])
