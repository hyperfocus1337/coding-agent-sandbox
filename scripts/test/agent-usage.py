#!/usr/bin/env python3
"""Run with python3 scripts/test/agent-usage.py."""

import importlib.util
import os
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "container" / "agent-usage.py"
spec = importlib.util.spec_from_file_location("agent_usage", SCRIPT)
assert spec and spec.loader
usage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(usage)

GEMINI = "node /usr/local/share/npm-global/node_modules/@google/gemini-cli/bundle/gemini.js"
CODEX = "node /usr/local/share/npm-global/node_modules/@openai/codex/bin/codex.js"


class AgentUsageTests(unittest.TestCase):
    def test_kind(self):
        self.assertEqual(usage.kind("claude", "claude --dangerously-skip-permissions"), "claude")
        self.assertEqual(usage.kind("node-MainThread", GEMINI), "gemini")
        self.assertEqual(usage.kind("opencode.exe", "/x/opencode.exe"), "opencode")
        self.assertEqual(usage.kind("pi", "pi"), "pi")
        self.assertIsNone(usage.kind("fish", "fish -C cd repo; pi --approve"))
        self.assertIsNone(usage.kind("pip", "pip install"))
        # the monitor holds the script, and so the claude pattern, in its command line
        script = SCRIPT.read_text()
        self.assertIsNone(usage.kind("python3", f"python3 -c {script}"))
        self.assertIsNone(usage.kind("watch", f"watch -t -n 1 -x python3 -c {script}"))

    def test_vm(self):
        # user nice system idle iowait irq softirq steal guest guest_nice
        stat = "cpu  100 20 30 5000 40 5 6 7 50 0\ncpu0 1 2 3 4 5 6 7 8 9 0\n"
        self.assertEqual(usage.vm_busy(stat), 100 + 20 + 30 + 5 + 6 + 7)
        meminfo = (
            "MemTotal:        8000 kB\nMemFree:         5000 kB\nBuffers:          100 kB\n"
            "Cached:           600 kB\nSReclaimable:     200 kB\nShmem:             50 kB\n"
        )
        self.assertEqual(usage.vm_memory(meminfo), (8000 - 5000 - 100 - 600 - 200 + 50) * 1024)

    def test_trees(self):
        # pid: (ppid, comm, args, ticks)
        table = {
            1: (0, "sleep", "sleep infinity", 0),
            10: (0, "fish", "fish -C cd a; claude", 0),
            11: (10, "claude", "claude", 0),
            12: (11, "node-MainThread", "node context7-mcp", 0),
            13: (11, "claude", "claude -p subagent", 0),
            20: (0, "node-MainThread", CODEX, 0),
            21: (20, "codex", "codex", 0),
        }
        self.assertEqual(
            {root: (name, sorted(pids)) for root, (name, pids) in usage.agent_trees(table).items()},
            {11: ("claude", [11, 12, 13]), 20: ("codex", [20, 21])},
        )

    def test_cpu_ticks(self):
        # utime + stime of this process, which os.times reports in seconds
        for _ in range(10**6):
            pass
        ticks = usage.processes()[os.getpid()][3]
        times = os.times()
        self.assertAlmostEqual(ticks / os.sysconf("SC_CLK_TCK"), times.user + times.system, delta=0.05)


if __name__ == "__main__":
    unittest.main()
