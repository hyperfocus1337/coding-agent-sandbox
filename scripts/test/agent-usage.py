#!/usr/bin/env python3
"""Run with python3 scripts/test/agent-usage.py."""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "sbx" / "run" / "agent-usage.py"
spec = importlib.util.spec_from_file_location("agent_usage", SCRIPT)
assert spec and spec.loader
usage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(usage)

GEMINI = (
    "node /usr/local/share/npm-global/node_modules/@google/gemini-cli/bundle/gemini.js"
)
CODEX = "node /usr/local/share/npm-global/node_modules/@openai/codex/bin/codex.js"


class AgentUsageTests(unittest.TestCase):
    def test_kind(self):
        self.assertEqual(
            usage.kind("claude", "claude --dangerously-skip-permissions"), "claude"
        )
        self.assertEqual(usage.kind("node-MainThread", GEMINI), "gemini")
        self.assertEqual(usage.kind("opencode.exe", "/x/opencode.exe"), "opencode")
        self.assertEqual(usage.kind("pi", "pi"), "pi")
        self.assertEqual(usage.kind("freehand", "freehand -c"), "freehand")
        self.assertEqual(
            usage.kind("python3.15", "/x/venv/bin/python /x/venv/bin/freehand -c"),
            "freehand",
        )
        self.assertIsNone(usage.kind("fish", "fish -C cd repo; freehand -c"))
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
        self.assertEqual(
            usage.vm_memory(meminfo), (8000 - 5000 - 100 - 600 - 200 + 50) * 1024
        )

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
            {
                root: (name, sorted(pids))
                for root, (name, pids) in usage.agent_trees(table).items()
            },
            {11: ("claude", [11, 12, 13]), 20: ("codex", [20, 21])},
        )

    def test_cpu_ticks(self):
        # utime + stime of this process, which os.times reports in seconds
        for _ in range(10**6):
            pass
        ticks = usage.processes()[os.getpid()][3]
        times = os.times()
        self.assertAlmostEqual(
            ticks / os.sysconf("SC_CLK_TCK"), times.user + times.system, delta=0.05
        )

    def test_age(self):
        self.assertEqual(
            [usage.age(s) for s in (-1, 59, 60, 3599, 3660, 90000)],
            ["0s", "59s", "1m", "59m", "1h01m", "1d01h"],
        )

    def test_clip(self):
        self.assertEqual(usage.clip("abc", 3), "abc")
        self.assertEqual(usage.clip("abcd", 3), "ab…")

    def test_session_rows(self):
        with tempfile.TemporaryDirectory() as tmp:
            usage.CLAUDE_DIR = Path(tmp)
            (usage.CLAUDE_DIR / "sessions").mkdir()
            (usage.CLAUDE_DIR / "projects" / "-Users-example-Repositories-org-a").mkdir(
                parents=True
            )

            def session(pid, start, sid, **rest):
                record = {"pid": pid, "procStart": str(start), "sessionId": sid, **rest}
                (usage.CLAUDE_DIR / "sessions" / f"{pid}.json").write_text(
                    json.dumps(record)
                )

            session(
                11,
                500,
                "s1",
                cwd="/Users/example/Repositories/org/a",
                name="a-01",
                status="idle",
                statusUpdatedAt=40_000,
                startedAt=10_000,
            )
            session(
                21,
                700,
                "s2",
                cwd="/data/notes/src",
                name="a-02",
                status="busy",
            )
            session(31, 1, "stale", name="old")  # a reused pid: the start time differs
            (
                usage.CLAUDE_DIR
                / "projects"
                / "-Users-example-Repositories-org-a"
                / "s1.jsonl"
            ).write_text(
                '{"type":"ai-title","aiTitle":"First"}\n{"type":"user"}\n'
                '{"type":"custom-title","customTitle":"Renamed"}\n{"type":"ai-title","aiTitle":"Later"}\n'
            )
            (usage.CLAUDE_DIR / "history.jsonl").write_text(
                '{"display":"hello\\nmore","sessionId":"s2"}\n{"display":"second","sessionId":"s2"}\n'
            )
            # pid: (ppid, comm, args, ticks, start ticks)
            table = {
                11: (0, "claude", "claude", 0, 500),
                12: (11, "node", "node mcp", 0, 510),
                21: (0, "claude", "claude", 0, 700),
                31: (0, "codex", "codex", 0, 900),
            }
            cpu = {11: 1.0, 12: 2.0, 21: 0.5, 31: 0.0}
            mem = {11: 100, 12: 50, 21: 10, 31: 20}
            rows = usage.session_rows(table, cpu, mem, now=100.0, uptime=20.0, hz=100)
        by_pid = {r[1]: r for r in rows}
        # startedAt is wall-clock, so it wins over the /proc age (20 - 500 / 100 = 15)
        self.assertEqual(
            by_pid[11],
            ["claude", 11, "org/a", "a-01", "idle 1m", 90.0, 3.0, 150, "Renamed"],
        )
        self.assertEqual(
            by_pid[21],
            ["claude", 21, "/data/notes/src", "a-02", "busy", 13.0, 0.5, 10, "hello"],
        )
        self.assertEqual(
            by_pid[31][3:5], ["", ""]
        )  # no session index, so no name or status
        claude = [r[1] for r in rows if r[0] == "claude"]
        self.assertEqual(claude, [21, 11])  # by project key, oldest first


if __name__ == "__main__":
    unittest.main()
