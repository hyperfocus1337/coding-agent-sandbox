#!/usr/bin/env python3
"""Run with python3 scripts/test/transcript.py. Needs rg, as the script does."""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).parents[1] / "agents" / "transcript.py"
spec = importlib.util.spec_from_file_location("transcript", SCRIPT)
assert spec and spec.loader
transcript = importlib.util.module_from_spec(spec)
spec.loader.exec_module(transcript)

CLAUDE_ID = "29c3ba0c-83e8-4993-bdd4-aa3699533223"
PI_ID = "01a1127d-9dab-71f9-8133-4408d68ca912"


def write(path, *records):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        "".join(json.dumps(r, separators=(",", ":")) + "\n" for r in records)
    )


class TranscriptTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def by_agent(self, pattern):
        return {r["agent"]: r for r in transcript.matches(self.home, pattern)}

    def test_claude_title_and_subagent_hit(self):
        project = self.home / ".claude/projects/-Users-me--local-share-chezmoi"
        write(
            project / f"{CLAUDE_ID}.jsonl",
            {
                "type": "user",
                "cwd": "/Users/me/.local/share/chezmoi",
                "message": {"role": "user", "content": "hi"},
            },
            {"type": "ai-title", "aiTitle": "Old title"},
            {"type": "custom-title", "customTitle": "Fix fish prompt"},
            {"type": "ai-title", "aiTitle": "Newer AI title"},
        )
        # The pattern is only in the subagent transcript, so the hit is the parent session
        write(project / CLAUDE_ID / "subagents/agent-a1.jsonl", {"text": "needle"})
        write(
            project / CLAUDE_ID / "subagents/agent-a1.meta.json",
            {"agentType": "Explore", "description": "Find the hook"},
        )
        write(project / CLAUDE_ID / "subagents/agent-a2.jsonl", {})
        write(project / CLAUDE_ID / "tool-results/toolu_1.txt", {})
        row = self.by_agent("needle")["claude"]
        self.assertEqual(row["path"], str(project / f"{CLAUDE_ID}.jsonl"))
        self.assertEqual(row["project"], "chezmoi")
        self.assertEqual(row["about"], "Fix fish prompt")
        self.assertEqual(row["name"], "claude-fix-fish-prompt-99533223")
        self.assertEqual(row["contents"], [("subagents/", 2), ("tool-results/", 1)])
        # agent-a2 has no .meta.json, so it keeps its name
        self.assertEqual(
            row["renames"],
            [
                "agent-a1.jsonl",
                "agent-a1-explore-find-the-hook.jsonl",
                "agent-a1.meta.json",
                "agent-a1-explore-find-the-hook.meta.json",
            ],
        )

    def test_omp_logs_are_tool_output(self):
        sid = "01a11ac3-a9ab-7108-a9b5-52bacdf80115"
        session = (
            self.home / f".omp/agent/sessions/-x/2026-10-08T09-06-33-003Z_{sid}.jsonl"
        )
        write(session, {"type": "title", "title": "needle"})
        write(session.with_name(session.stem) / "7.bash.log", {})
        self.assertEqual(
            self.by_agent("needle")["omp"]["contents"], [("tool-output/", 1)]
        )

    def test_pi_name_cleared_falls_back_to_first_prompt(self):
        # A dot in the folder name must not be read as a file suffix
        folder = self.home / ".pi/agent/sessions/--Users-me-.local-share-chezmoi--"
        write(
            folder / f"2026-10-06T18-33-04-688Z_{PI_ID}.jsonl",
            {"type": "session", "id": PI_ID, "cwd": "/Users/me/.local/share/chezmoi"},
            {
                "type": "message",
                "message": {
                    "role": "user",
                    "content": [{"type": "text", "text": "Fix cas.fish\nnow"}],
                },
            },
            {"type": "session_info", "name": "Named"},
            {"type": "session_info", "name": ""},
            {
                "type": "message",
                "message": {
                    "role": "assistant",
                    "content": [{"type": "text", "text": "needle"}],
                },
            },
        )
        row = self.by_agent("needle")["pi"]
        self.assertEqual(row["about"], "Fix cas.fish now")
        self.assertEqual(row["name"], "pi-fix-cas-fish-now-d68ca912")
        self.assertEqual(row["contents"], [])

    def test_codex_index_title_and_history_prompt(self):
        sid = "01a0de35-6582-7c02-ae4b-0df5d7be1020"
        write(
            self.home
            / f".codex/sessions/2026/09/26/rollout-2026-09-26T16-53-56-{sid}.jsonl",
            {
                "type": "session_meta",
                "payload": {"id": sid, "cwd": "/workspaces/sandbox"},
            },
            {"type": "response_item", "payload": {"text": "needle"}},
        )
        write(
            self.home / ".codex/history.jsonl",
            {"session_id": sid, "text": "First prompt"},
        )
        self.assertEqual(self.by_agent("needle")["codex"]["about"], "First prompt")
        write(
            self.home / ".codex/session_index.jsonl",
            {"id": sid, "thread_name": "Add mounts table"},
        )
        row = self.by_agent("needle")["codex"]
        self.assertEqual(row["about"], "Add mounts table")
        self.assertEqual(row["prompt"], "First prompt")
        self.assertEqual(row["project"], "sandbox")

    def test_container_listing_finds_a_session_by_its_name(self):
        session = self.home / f".pi/agent/sessions/-x/time_{PI_ID}.jsonl"
        write(
            session,
            {"type": "session", "id": PI_ID, "cwd": "/workspaces/notes"},
            {"type": "session_info", "name": "Denote for Meeting Notes"},
        )
        result = subprocess.run(
            [sys.executable, "-c", SCRIPT.read_text(), "--list", "Meeting Notes"],
            env={**os.environ, "HOME": str(self.home)},
            capture_output=True,
            text=True,
            check=True,
        )
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["path"], str(session))
        self.assertEqual(rows[0]["about"], "Denote for Meeting Notes")

    def test_the_other_side_is_a_sandbox_with_the_sbx_runtime(self):
        self.assertEqual(
            transcript.remote("example", stdin=True),
            ["docker", "exec", "-i", "-u", "user", "example"],
        )
        with mock.patch.object(transcript, "REMOTE", "sandbox"):
            self.assertEqual(transcript.remote("example"), ["sbx", "exec", "example"])

    def test_no_match(self):
        write(
            self.home / ".omp/agent/sessions/-x/a.jsonl",
            {"type": "title", "title": "x"},
        )
        self.assertEqual(transcript.matches(self.home, "needle"), [])


if __name__ == "__main__":
    unittest.main()
