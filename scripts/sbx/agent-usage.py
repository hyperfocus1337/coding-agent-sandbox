#!/usr/bin/env python3
"""Count the agent processes in the container and the CPU and memory they use.

Run from the repository root via: just agent-usage (totals per agent), or
just agent-sessions (one row per session, with its name, which passes --sessions).
"""

# --- Contents ---
# Imports
# Agent patterns
# Process table
# Agent trees
# Measurement
# Claude session names
# Views
# Command-line entry point

# --- Imports ---
import json
import os
import re
import shutil
import sys
import time
from collections import defaultdict
from pathlib import Path

# --- Agent patterns ---
# Each pattern is matched against the process name and the command line. The native
# CLIs have their own process name. The Node-based ones all run as `node`, so their
# package path in the command line finds them. Freehand is a Python script: its process has the
# name of the script, or of the Python that runs it.
AGENTS = {
    "claude": r"^claude$|@anthropic-ai/claude-code/",
    "codex": r"^codex$|@openai/codex/",
    "gemini": r"@google/gemini-cli/",
    "duo": r"@gitlab/duo-cli/",
    "opencode": r"^opencode",
    "pi": r"^pi$",
    "omp": r"^omp$",
    "freehand": r"^freehand$|/bin/freehand( |$)",
}


def kind(comm, args):
    # A monitor (this one, another `just agent-usage`, and the watch that starts each) holds
    # this script in its command line, so the patterns above would match it as claude.
    if __doc__ in args:
        return None
    return next(
        (
            name
            for name, pattern in AGENTS.items()
            if re.search(pattern, comm) or re.search(pattern, args)
        ),
        None,
    )


# --- Process table ---
def processes():
    """Map each live pid to (ppid, comm, args, cpu ticks, start ticks after boot)."""
    table = {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            stat = (entry / "stat").read_text()
            args = (
                (entry / "cmdline")
                .read_bytes()
                .replace(b"\0", b" ")
                .decode(errors="replace")
                .strip()
            )
        except OSError:
            continue  # exited while we read it
        # comm is in parentheses and can hold spaces or parentheses itself
        comm = stat[stat.index("(") + 1 : stat.rindex(")")]
        state, ppid, *rest = stat[stat.rindex(")") + 2 :].split()
        if state == "Z":
            continue  # a zombie holds no memory and uses no CPU
        # rest starts at field 5 of proc_pid_stat(5): utime is 14, stime 15, starttime 22
        table[int(entry.name)] = (
            int(ppid),
            comm,
            args,
            int(rest[9]) + int(rest[10]),
            int(rest[17]),
        )
    return table


# --- Agent trees ---
def agent_trees(table):
    """Map each topmost agent pid to (kind, every pid in its tree).

    The tree holds what the agent started: MCP servers, shells, the tools it runs. An
    agent started by another agent (a subagent) is part of that tree, not a session.
    """
    children = defaultdict(list)
    for pid, (ppid, *_) in table.items():
        children[ppid].append(pid)
    trees = {}
    stack = [(pid, None) for pid, (ppid, *_) in table.items() if ppid not in table]
    while stack:
        pid, root = stack.pop()
        if root is None and (name := kind(*table[pid][1:3])):
            root = pid
            trees[root] = (name, [])
        if root is not None:
            trees[root][1].append(pid)
        stack += [(child, root) for child in children[pid]]
    return trees


# --- Measurement ---
def memory(pid):
    """Proportional set size in bytes: shared pages are split across the processes that
    map them, so the sum over many processes does not count a shared library twice."""
    try:
        for line in Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines():
            if line.startswith("Pss:"):
                return int(line.split()[1]) * 1024
    except OSError:
        pass
    try:
        return int(Path(f"/proc/{pid}/statm").read_text().split()[1]) * os.sysconf(
            "SC_PAGE_SIZE"
        )
    except OSError:
        return 0


# Docker does not give a container its own /proc/stat and /proc/meminfo, so these hold
# the whole VM: the kernel, the Docker daemon, and every container. htop reads them for
# its header meters.
def vm_busy(stat):
    """CPU ticks the VM has spent busy since boot, from the text of /proc/stat. guest
    and guest_nice are left out: user and nice already hold them."""
    user, nice, system, _idle, _iowait, irq, softirq, steal = map(
        int, stat.split()[1:9]
    )
    return user + nice + system + irq + softirq + steal


def vm_memory(meminfo):
    """Used memory in bytes from the text of /proc/meminfo, with the same formula as
    htop: page cache and reclaimable kernel caches are not used, shared memory is."""
    kib = {
        key: int(value.split()[0])
        for key, value in (line.split(":") for line in meminfo.splitlines())
    }
    free = (
        kib["MemFree"]
        + kib["Buffers"]
        + kib["Cached"]
        + kib["SReclaimable"]
        - kib["Shmem"]
    )
    return (kib["MemTotal"] - free) * 1024


def size(n):
    return f"{n / 2**30:.2f} GiB" if n >= 2**30 else f"{n / 2**20:.0f} MiB"


# --- Claude session names ---
# Claude writes one $CLAUDE_CONFIG_DIR/sessions/<pid>.json per running session, with its
# name, cwd and status: the index `claude agents` reads. The file stays after the process
# exits, so procStart, the start time from /proc/<pid>/stat, tells a live session from a
# reused pid. Codex, Pi and Oh My Pi keep no such index, so their rows have no name.
CLAUDE_DIR = Path(os.environ.get("CLAUDE_CONFIG_DIR", "/home/agent/.claude"))


def claude_session(pid, start):
    try:
        session = json.loads((CLAUDE_DIR / "sessions" / f"{pid}.json").read_text())
    except (OSError, ValueError):
        return {}
    return session if session.get("procStart") == str(start) else {}


def title(session_id):
    """The last /rename title, else the last title Claude wrote, as `just sessions` shows.
    The transcript directory is the encoded cwd, so a glob on the id finds it."""
    custom = ai = ""
    for transcript in CLAUDE_DIR.glob(f"projects/*/{session_id}.jsonl"):
        try:
            lines = transcript.read_text(errors="replace").splitlines()
        except OSError:
            continue
        for line in lines:
            if '"type":"custom-title"' in line or '"type":"ai-title"' in line:
                record = json.loads(line)
                custom = record.get("customTitle") or custom
                ai = record.get("aiTitle") or ai
    return custom or ai


def first_prompts(session_ids):
    """The first prompt of each session, the fallback for a session without a title.
    history.jsonl holds one record per submitted prompt, oldest first."""
    prompts = {}
    try:
        lines = (CLAUDE_DIR / "history.jsonl").read_text(errors="replace").splitlines()
    except OSError:
        return prompts
    for line in lines:
        if any(session_id in line for session_id in session_ids - prompts.keys()):
            record = json.loads(line)
            prompts.setdefault(
                record.get("sessionId"), record.get("display", "").split("\n")[0]
            )
    return prompts


# --- Views ---
def age(seconds):
    seconds = int(max(seconds, 0))
    if seconds < 60:
        return f"{seconds}s"
    if seconds < 3600:
        return f"{seconds // 60}m"
    if seconds < 86400:
        return f"{seconds // 3600}h{seconds // 60 % 60:02d}m"
    return f"{seconds // 86400}d{seconds // 3600 % 24:02d}h"


def clip(text, width):
    return text if len(text) <= width else text[: width - 1] + "…"


def sample(interval):
    """The process table, and the CPU % and memory of each process in it."""
    # /proc/<pid>/stat holds the CPU time since start, so CPU now is the difference
    # between two reads. A process that started in between used all of its time in it.
    before = {pid: row[3] for pid, row in processes().items()}
    vm_before = vm_busy(Path("/proc/stat").read_text())
    time.sleep(interval)
    table = processes()
    vm_after = vm_busy(Path("/proc/stat").read_text())
    hz = os.sysconf("SC_CLK_TCK")
    cpu = {
        p: max(row[3] - before.get(p, 0), 0) / hz / interval * 100
        for p, row in table.items()
    }
    mem = {p: memory(p) for p in table}
    return table, cpu, mem, (vm_after - vm_before) / hz / interval * 100


def totals_view(interval):
    table, cpu, mem, vm_cpu = sample(interval)

    def usage(pids):
        return [len(pids), sum(cpu[p] for p in pids), sum(mem[p] for p in pids)]

    # Each process is measured once, so the agents and system rows add up to the
    # container row. Everything outside the agent trees is the container itself: PID 1,
    # the shells docker exec starts, and this monitor.
    totals = defaultdict(lambda: [0, 0, 0.0, 0])  # sessions, processes, cpu %, memory
    in_agents = set()
    for name, pids in agent_trees(table).values():
        in_agents.update(pids)
        totals[name] = [totals[name][0] + 1] + [
            a + b for a, b in zip(totals[name][1:], usage(pids))
        ]
    agents = [sum(col) for col in zip(*totals.values())] or [0, 0, 0.0, 0]
    system = [""] + usage([p for p in table if p not in in_agents])
    container = [""] + usage(list(table))
    # The other namespaces are not visible from here, so the VM has no process count.
    vm = ["", "", vm_cpu, vm_memory(Path("/proc/meminfo").read_text())]

    line = "{:<10}{:>9}{:>11}{:>8}{:>11}"

    def row(name, sessions, procs, cpu, mem):
        print(line.format(name, sessions, procs, f"{cpu:.1f}%", size(mem)))

    print(line.format("AGENT", "SESSIONS", "PROCESSES", "CPU", "MEMORY"))
    for name, values in sorted(totals.items(), key=lambda item: -item[1][3]):
        row(name, *values)
    print("-" * 49)
    row("agents", *agents)
    row("system", *system)
    row("container", *container)
    row("vm", *vm)
    print(
        f"\nCPU: share of one core over {interval:.0f} s ({os.cpu_count()} cores). Memory: PSS, vm: used as in htop."
    )
    print(
        "agents: each agent with all its child processes. system: PID 1, the shells docker exec starts, this monitor."
    )
    print(
        "vm: the whole Docker VM, as in the htop header: the kernel, the Docker daemon, all containers."
    )


def session_rows(table, cpu, mem, now, uptime, hz):
    """One row per agent session: agent, pid, project, name, status, up, cpu, memory,
    about. Sorted by project, then oldest first."""
    rows = []
    for root, (name, pids) in agent_trees(table).items():
        start = table[root][4]
        session = claude_session(root, start) if name == "claude" else {}
        try:
            cwd = session.get("cwd") or os.readlink(f"/proc/{root}/cwd")
        except OSError:
            cwd = "?"
        status = session.get("status", "")
        if status and "statusUpdatedAt" in session:
            status += " " + age(now - session["statusUpdatedAt"] / 1000)
        rows.append(
            [
                name,
                root,
                cwd.removeprefix("/workspaces/groups/").removeprefix(
                    "/workspaces/projects/"
                ),
                session.get("name", ""),
                status,
                # The VM clock stops while the host sleeps, so /proc ages run short. Claude
                # records its start in wall-clock time, which is what the user counts in.
                now - session["startedAt"] / 1000
                if "startedAt" in session
                else uptime - start / hz,
                sum(cpu[p] for p in pids),
                sum(mem[p] for p in pids),
                session.get("sessionId", ""),
            ]
        )
    rows.sort(key=lambda r: (r[2], -r[5]))
    ids = {r[8] for r in rows if r[8]}
    titles = {i: title(i) for i in ids}
    prompts = first_prompts({i for i in ids if not titles[i]})
    for r in rows:
        r[8] = titles.get(r[8]) or prompts.get(r[8], "")
    return rows


def sessions_view(interval):
    table, cpu, mem, _ = sample(interval)
    uptime = float(Path("/proc/uptime").read_text().split()[0])
    rows = session_rows(table, cpu, mem, time.time(), uptime, os.sysconf("SC_CLK_TCK"))
    # What a session is about comes first. It is cut to 40 characters, so the columns
    # after it stay in place. An agent without a session index has no name, so its
    # project stands in for one.
    cells = [
        [
            clip(about, 40) or "-",
            name or project,
            agent,
            status or "-",
            age(up),
            f"{c:.1f}%",
            size(m),
            str(pid),
            project,
        ]
        for agent, pid, project, name, status, up, c, m, about in rows
    ]
    header = [
        "ABOUT",
        "NAME",
        "AGENT",
        "STATUS",
        "UP",
        "CPU",
        "MEMORY",
        "PID",
        "PROJECT",
    ]
    right = {"PID", "UP", "CPU", "MEMORY"}
    widths = [max(len(c[i]) for c in [header, *cells]) for i in range(len(header))]
    # watch sets COLUMNS, so the last column is cut to the terminal instead of wrapping
    columns = shutil.get_terminal_size().columns

    def line(values):
        text = "  ".join(
            v.rjust(w) if h in right else v.ljust(w)
            for h, v, w in zip(header, values, widths)
        )
        return text.rstrip()[:columns]

    print(line(header))
    for c in cells:
        print(line(c))
    busy = sum(r[4].startswith("busy") for r in rows)
    print(
        f"\n{len(rows)} sessions, {busy} busy. CPU: share of one core over {interval:.0f} s. Memory: PSS."
    )
    print(
        "Each row counts the agent with all its child processes. Session ids to resume: just sessions"
    )


# --- Command-line entry point ---
def main():
    if "--sessions" in sys.argv:
        sessions_view(1.0)
    else:
        totals_view(1.0)


if __name__ == "__main__":
    main()
