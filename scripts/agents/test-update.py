#!/usr/bin/env python3
"""Check agent update routing without installing packages: python3 scripts/agents/test-update.py."""

import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]

with tempfile.TemporaryDirectory() as directory:
    scratch = Path(directory)
    bin_dir = scratch / "bin"
    bin_dir.mkdir()
    log = scratch / "commands"
    mock = bin_dir / "mock"
    mock.write_text('''#!/usr/bin/env bash
name=${0##*/}
printf '%s|%s|%s\n' "$name" "$*" "${PNPM_HOME:-}" >> "$TEST_LOG"
case "$name:$*" in
    'pnpm:bin -g') printf '%s\n' "$TEST_PNPM_BIN" ;;
    'claude:plugin list --json') printf '[]\n' ;;
    'pi:update --all') exit "${TEST_PI_STATUS:-0}" ;;
    docker:*) exit "${TEST_DOCKER_STATUS:-0}" ;;
esac
''')
    mock.chmod(0o755)
    for name in ("pi", "omp", "claude", "codex", "pnpm", "docker"):
        (bin_dir / name).symlink_to(mock)

    env = dict(os.environ, PATH=f"{bin_dir}:{os.environ['PATH']}",
               TEST_LOG=str(log), TEST_PNPM_BIN=str(bin_dir), PNPM_HOME="/host/pnpm")
    env.pop("DEVCONTAINER", None)

    def run(*, container=False, pi_status=0, docker_status=0, pnpm_bin=None):
        log.write_text("")
        current = dict(env, TEST_PI_STATUS=str(pi_status),
                       TEST_DOCKER_STATUS=str(docker_status),
                       TEST_PNPM_BIN=str(pnpm_bin or bin_dir))
        if container:
            current["DEVCONTAINER"] = "true"
        result = subprocess.run(["just", "update-agents"], cwd=ROOT, env=current,
                                capture_output=True, text=True)
        return result.returncode, log.read_text()

    code, commands = run()
    assert code == 0, commands
    assert "pi|update --all|/host/pnpm" in commands
    assert "pnpm|add -g @openai/codex@latest|/host/pnpm" in commands
    assert commands.count("docker|") == 1

    code, commands = run(container=True)
    assert code == 0, commands
    assert "pnpm|add -g @openai/codex@latest|/usr/local/share/npm-global" in commands
    assert "docker|" not in commands

    code, commands = run(pi_status=1)
    assert code != 0
    assert "omp|update|" in commands
    assert "claude|update|" in commands
    assert "docker|" in commands

    code, commands = run(docker_status=1)
    assert code != 0

    code, commands = run(pnpm_bin=scratch / "different-install")
    assert code != 0
    assert "pnpm|add -g" not in commands
    assert "docker|" in commands

print("Agent update checks passed.")
