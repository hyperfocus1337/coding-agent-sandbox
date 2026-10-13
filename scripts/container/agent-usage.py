#!/usr/bin/env python3
"""Count the agent processes in the container and the CPU and memory they use.

Run from the repository root via: just agent-usage
"""

# --- Contents ---
# Imports
# Agent patterns
# Process table
# Agent trees
# Measurement
# Command-line entry point

# --- Imports ---
import os
import re
import time
from collections import defaultdict
from pathlib import Path

# --- Agent patterns ---
# Each pattern is matched against the process name and the command line. The native
# CLIs have their own process name. The Node-based ones all run as `node`, so their
# package path in the command line finds them.
AGENTS = {
    "claude": r"^claude$|@anthropic-ai/claude-code/",
    "codex": r"^codex$|@openai/codex/",
    "gemini": r"@google/gemini-cli/",
    "duo": r"@gitlab/duo-cli/",
    "opencode": r"^opencode",
    "pi": r"^pi$",
    "omp": r"^omp$",
}


def kind(comm, args):
    # A monitor (this one, another `just agent-usage`, and the watch that starts each) holds
    # this script in its command line, so the patterns above would match it as claude.
    if __doc__ in args:
        return None
    return next((name for name, pattern in AGENTS.items() if re.search(pattern, comm) or re.search(pattern, args)), None)


# --- Process table ---
def processes():
    """Map each live pid to (ppid, comm, args, cpu ticks)."""
    table = {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            stat = (entry / "stat").read_text()
            args = (entry / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace").strip()
        except OSError:
            continue  # exited while we read it
        # comm is in parentheses and can hold spaces or parentheses itself
        comm = stat[stat.index("(") + 1 : stat.rindex(")")]
        state, ppid, *rest = stat[stat.rindex(")") + 2 :].split()
        if state == "Z":
            continue  # a zombie holds no memory and uses no CPU
        # rest starts at field 5 of proc_pid_stat(5): utime is 14, stime 15
        table[int(entry.name)] = (int(ppid), comm, args, int(rest[9]) + int(rest[10]))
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
        return int(Path(f"/proc/{pid}/statm").read_text().split()[1]) * os.sysconf("SC_PAGE_SIZE")
    except OSError:
        return 0


# Docker does not give a container its own /proc/stat and /proc/meminfo, so these hold
# the whole VM: the kernel, the Docker daemon, and every container. htop reads them for
# its header meters.
def vm_busy(stat):
    """CPU ticks the VM has spent busy since boot, from the text of /proc/stat. guest
    and guest_nice are left out: user and nice already hold them."""
    user, nice, system, _idle, _iowait, irq, softirq, steal = map(int, stat.split()[1:9])
    return user + nice + system + irq + softirq + steal


def vm_memory(meminfo):
    """Used memory in bytes from the text of /proc/meminfo, with the same formula as
    htop: page cache and reclaimable kernel caches are not used, shared memory is."""
    kib = {key: int(value.split()[0]) for key, value in (line.split(":") for line in meminfo.splitlines())}
    free = kib["MemFree"] + kib["Buffers"] + kib["Cached"] + kib["SReclaimable"] - kib["Shmem"]
    return (kib["MemTotal"] - free) * 1024


def size(n):
    return f"{n / 2**30:.2f} GiB" if n >= 2**30 else f"{n / 2**20:.0f} MiB"


# --- Command-line entry point ---
def main():
    # /proc/<pid>/stat holds the CPU time since start, so CPU now is the difference
    # between two reads. A process that started in between used all of its time in it.
    interval = 1.0
    before = {pid: row[3] for pid, row in processes().items()}
    vm_before = vm_busy(Path("/proc/stat").read_text())
    time.sleep(interval)
    table = processes()
    vm_after = vm_busy(Path("/proc/stat").read_text())
    hz = os.sysconf("SC_CLK_TCK")

    # Each process is measured once, so the agents and system rows add up to the
    # container row.
    cpu = {p: max(row[3] - before.get(p, 0), 0) / hz / interval * 100 for p, row in table.items()}
    mem = {p: memory(p) for p in table}

    def usage(pids):
        return [len(pids), sum(cpu[p] for p in pids), sum(mem[p] for p in pids)]

    # Everything outside the agent trees is the container itself: PID 1, the shells
    # docker exec starts, and this monitor.
    totals = defaultdict(lambda: [0, 0, 0.0, 0])  # sessions, processes, cpu %, memory
    in_agents = set()
    for name, pids in agent_trees(table).values():
        in_agents.update(pids)
        totals[name] = [totals[name][0] + 1] + [a + b for a, b in zip(totals[name][1:], usage(pids))]
    agents = [sum(col) for col in zip(*totals.values())] or [0, 0, 0.0, 0]
    system = [""] + usage([p for p in table if p not in in_agents])
    container = [""] + usage(list(table))
    # The other namespaces are not visible from here, so the VM has no process count.
    vm = ["", "", (vm_after - vm_before) / hz / interval * 100, vm_memory(Path("/proc/meminfo").read_text())]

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
    print(f"\nCPU: share of one core over {interval:.0f} s ({os.cpu_count()} cores). Memory: PSS, vm: used as in htop.")
    print("agents: each agent with all its child processes. system: PID 1, the shells docker exec starts, this monitor.")
    print("vm: the whole Docker VM, as in the htop header: the kernel, the Docker daemon, all containers.")

if __name__ == "__main__":
    main()
