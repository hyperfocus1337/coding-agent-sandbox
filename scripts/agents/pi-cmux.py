#!/usr/bin/env python3
"""Run Pi through docker exec and report state to the launching cmux surface."""

# --- Contents ---
# Imports
# Status key
# Target validation
# Socket publishing
# Container lifecycle
# Command-line entry point

# --- Imports ---
import os
import signal
import socket
import subprocess
import sys
import time
from pathlib import Path
from uuid import UUID

# --- Status key ---
# cmux answers OK to set_status with the key `pi`, `omp` or `codex`, but does not store
# the entry: its own agent integrations keep those keys. So the status needs another key.
STATUS_KEY = "pi_sandbox"
# Runs the docker exec client, and stops Pi in the container when the terminal closes.
EXEC = str(Path(__file__).with_name("exec.sh"))


# --- Target validation ---
def target():
    workspace = os.environ.get("CMUX_WORKSPACE_ID")
    surface = os.environ.get("CMUX_SURFACE_ID")
    path = os.environ.get("CMUX_SOCKET_PATH") or os.environ.get("CMUX_SOCKET")
    if not (workspace and surface and path):
        return None
    # Never put unvalidated environment values in the line-based socket protocol.
    return path, str(UUID(workspace)), str(UUID(surface))


# --- Socket publishing ---
def publish(destination, state):
    path, workspace, surface = destination
    scope = f"--tab={workspace} --panel={surface}"
    lifecycle = "unknown" if state == "closed" else state
    commands = [f"set_agent_lifecycle pi {lifecycle} {scope}"]
    if state == "closed":
        commands.append(f"clear_status {STATUS_KEY} {scope}")
    else:
        icon = "bolt.fill" if state == "running" else "pause.circle.fill"
        commands.append(f"set_status {STATUS_KEY} {state} --icon={icon} {scope}")
    password = os.environ.get("CMUX_SOCKET_PASSWORD")
    if password:
        if "\n" in password or "\r" in password:
            raise ValueError("Invalid CMUX_SOCKET_PASSWORD")
        commands.insert(0, f"auth {password}")
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(2)
        client.connect(path)
        with client.makefile("rb") as reader:
            for command in commands:
                client.sendall((command + "\n").encode())
                response = reader.readline(4096)
                if not response.startswith(b"OK"):
                    raise OSError(
                        response.decode(errors="replace").strip() or "cmux disconnected"
                    )


# --- Container lifecycle ---
def hang_up(*_):
    # A closed terminal sends SIGHUP, which would end Python before the cleanup in run().
    # Both the shell and uv send one, so ignore the next: it would cut that cleanup short.
    # The terminal is gone, so a warning on stderr would raise and skip that cleanup too.
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stderr.fileno())
    sys.exit(129)


def run(container, command):
    docker = ["docker", "exec", "-u", "user", container]
    interactive = ["bash", EXEC, container, command]
    destination = target()
    if destination is None:
        return os.execvp("bash", interactive)

    # This directory lives only in the container. No host socket or credential is passed in.
    prefix = "/tmp/cmux-pi."
    directory = subprocess.check_output(
        docker + ["mktemp", "-d", f"{prefix}XXXXXXXXXX"], text=True, timeout=5
    ).strip()
    if (
        not directory.startswith(prefix)
        or not directory[len(prefix) :].isascii()
        or not directory[len(prefix) :].isalnum()
    ):
        raise ValueError("Invalid temporary directory from docker exec")
    child = None
    previous = None
    bridge_error = None
    started = time.monotonic()
    old_int = signal.signal(signal.SIGINT, lambda *_: None)
    old_term = signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    old_hup = signal.signal(signal.SIGHUP, hang_up)
    try:
        child = subprocess.Popen(
            interactive + ["-e", f"CMUX_PI_STATE_FILE={directory}/state"]
        )
        while child.poll() is None:
            try:
                # Read at most 32 bytes. The container cannot select a socket command or target.
                result = subprocess.run(
                    docker + ["head", "-c", "32", f"{directory}/state"],
                    capture_output=True,
                    timeout=3,
                    check=False,
                )
                state = result.stdout.decode(errors="replace").strip()
                if result.returncode == 0 and state in {"running", "idle", "closed"}:
                    if state != previous:
                        publish(destination, state)
                        previous = state
                    bridge_error = None
                elif time.monotonic() - started >= 5:
                    bridge_error = "No lifecycle state. Check the cmux-state Pi extension and Docker connection."
            except subprocess.TimeoutExpired:
                bridge_error = "Docker state read timed out after 3 seconds."
            except OSError as error:
                bridge_error = str(error)
            # shortcut: sample the latest state once per second; use an event stream
            # if sub-second transitions or tool Feed events become necessary.
            time.sleep(1)
        exit_code = child.wait()
        # Do not write over Pi's terminal UI. Report only an unresolved failure after exit.
        if bridge_error is not None:
            print(
                f"[pi-cmux] State bridge did not recover: {bridge_error}",
                file=sys.stderr,
            )
        return exit_code
    finally:
        if child is not None and child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=3)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
        try:
            publish(destination, "closed")
        except OSError as error:
            print(f"[pi-cmux] Cannot clear cmux state: {error}", file=sys.stderr)
        try:
            subprocess.run(
                docker + ["rm", "-rf", "--", directory],
                capture_output=True,
                timeout=3,
                check=True,
            )
        except (OSError, subprocess.SubprocessError) as error:
            print(f"[pi-cmux] Cannot remove {directory}: {error}", file=sys.stderr)
        signal.signal(signal.SIGINT, old_int)
        signal.signal(signal.SIGTERM, old_term)
        signal.signal(signal.SIGHUP, old_hup)


# --- Command-line entry point ---
if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Usage: pi-cmux.py <container> <fish-command>")
    sys.exit(run(*sys.argv[1:]))
