#!/usr/bin/env python3
"""Run Pi through docker exec and report state to the launching cmux surface."""

# --- Contents ---
# Imports
# Status key
# Target validation
# Socket publishing
# AI naming channel
# Sleep prevention
# Container lifecycle
# Command-line entry point

# --- Imports ---
import json
import os
import signal
import socket
import subprocess
import sys
import threading
import time
from contextlib import suppress
from pathlib import Path
from uuid import UUID, uuid4

# --- Status key ---
# cmux answers OK to set_status with the key `pi`, `omp` or `codex`, but does not store
# the entry: its own agent integrations keep those keys. So the status needs another key.
STATUS_KEY = "pi_sandbox"
# Runs the docker exec client, and stops Pi in the container when the terminal closes.
EXEC = str(Path(__file__).parents[1] / "agents" / "exec.sh")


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
    _, workspace, surface = destination
    scope = f"--tab={workspace} --panel={surface}"
    lifecycle = "unknown" if state == "closed" else state
    commands = [f"set_agent_lifecycle pi {lifecycle} {scope}"]
    if state == "closed":
        commands.append(f"clear_status {STATUS_KEY} {scope}")
    else:
        icon = "bolt.fill" if state == "running" else "pause.circle.fill"
        commands.append(f"set_status {STATUS_KEY} {state} --icon={icon} {scope}")
    for response in socket_exchange(destination, commands):
        if not response.startswith(b"OK"):
            raise OSError(
                response.decode(errors="replace").strip() or "cmux disconnected"
            )


def socket_exchange(destination, commands):
    path, _, _ = destination
    commands = list(commands)
    password = os.environ.get("CMUX_SOCKET_PASSWORD")
    if password:
        if "\n" in password or "\r" in password:
            raise ValueError("Invalid CMUX_SOCKET_PASSWORD")
        commands.insert(0, f"auth {password}")
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(2)
        client.connect(path)
        with client.makefile("rb") as reader:
            responses = []
            for index, command in enumerate(commands):
                client.sendall((command + "\n").encode())
                response = reader.readline(8192)
                if not response.endswith(b"\n"):
                    raise OSError("Incomplete cmux response")
                if password and index == 0:
                    if not response.startswith(b"OK"):
                        raise OSError("cmux authentication failed")
                else:
                    responses.append(response)
            return responses


def naming_rpc(destination, params):
    request_id = str(uuid4())
    request = json.dumps(
        {"id": request_id, "method": "workspace.set_auto_title", "params": params}
    )
    response = json.loads(socket_exchange(destination, [request])[0])
    if (
        not isinstance(response, dict)
        or response.get("id") != request_id
        or response.get("ok") is not True
        or not isinstance(response.get("result"), dict)
    ):
        raise OSError("cmux auto-naming request rejected")
    return response["result"]


# --- AI naming channel ---
# This fixed program runs only in the container. No transcript or host identity crosses it.
NAMING_CHANNEL = """
import os, pathlib, stat, sys
root = pathlib.Path(sys.argv[1])
fd = os.open(root / 'naming-control.tmp', os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
with os.fdopen(fd, 'w') as out:
    out.write(sys.argv[2])
os.replace(root / 'naming-control.tmp', root / 'naming-control')
try:
    fd = os.open(root / 'naming-result', os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    with os.fdopen(fd, 'rb') as result:
        if stat.S_ISREG(os.fstat(result.fileno()).st_mode):
            sys.stdout.buffer.write(result.read(2049))
except FileNotFoundError:
    pass
"""


def naming_poll(destination, docker, directory, previous):
    _, workspace, surface = destination
    probe = naming_rpc(destination, {"probe": True, "workspace_id": workspace})
    # shortcut: support Automatic/Pi only; add container runners for other naming agents if needed.
    # cmux protects workspace and panel names separately. A manual workspace
    # name must not prevent an unnamed panel from getting an AI title.
    enabled = probe.get("enabled") is True and probe.get("summarizer_agent") in (
        None,
        "pi",
    )
    control = json.dumps({"enabled": enabled, "expires_at": time.time() + 15})
    result = subprocess.run(
        docker + ["python3", "-c", NAMING_CHANNEL, directory, control],
        capture_output=True,
        timeout=3,
        check=True,
    )
    if not enabled or not result.stdout or len(result.stdout) > 2048:
        return previous
    record = json.loads(result.stdout)
    if not isinstance(record, dict):
        return previous
    epoch, revision, title = (
        record.get("epoch"),
        record.get("revision"),
        record.get("title"),
    )
    if not isinstance(epoch, str) or str(UUID(epoch)) != epoch:
        return previous
    if type(revision) is not int or revision < 0 or not isinstance(title, str):
        return previous
    if not 1 <= len(title) <= 50 or not title.isprintable() or title != title.strip():
        return previous
    identity = (epoch, revision, title)
    if identity != previous:
        # Recheck live settings after the container round trip. cmux preserves
        # manual names when it applies the title.
        probe = naming_rpc(destination, {"probe": True, "workspace_id": workspace})
        if probe.get("enabled") is not True or probe.get("summarizer_agent") not in (
            None,
            "pi",
        ):
            return previous
        current = subprocess.run(
            docker + ["python3", "-c", NAMING_CHANNEL, directory, control],
            capture_output=True,
            timeout=3,
            check=True,
        )
        if current.stdout != result.stdout:
            return previous
        naming_rpc(
            destination,
            {"workspace_id": workspace, "panel_id": surface, "title": title},
        )
    return identity


def mapping_poll(destination, docker, directory, mapping):
    result = subprocess.run(
        docker + ["head", "-c", "2049", f"{directory}/naming-result"],
        capture_output=True,
        timeout=3,
        check=True,
    )
    if len(result.stdout) > 2048:
        raise ValueError("Oversized session mapping")
    record = json.loads(result.stdout)
    session_id = record.get("session_id") if isinstance(record, dict) else None
    if not isinstance(session_id, str) or str(UUID(session_id)) != session_id:
        raise ValueError("Invalid Pi session ID")
    # The host selects the source and surface. The container supplies only a session ID.
    mapping.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    temporary = mapping.with_suffix(".tmp")
    temporary.write_text(
        json.dumps(
            {
                "session_id": session_id,
                "source": docker[-1],
                "surface_id": destination[2],
                "expires_at": time.time() + 60,
            }
        )
    )
    temporary.chmod(0o600)
    temporary.replace(mapping)


def naming_worker(destination, docker, directory, stop):
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    mapping = state / "agent-cmux" / f"{Path(directory).name}.json"
    previous = None
    try:
        while not stop.is_set():
            try:
                mapping_poll(destination, docker, directory, mapping)
            except (OSError, ValueError, subprocess.SubprocessError):
                # A missing or invalid identity must not keep a previous session mapped.
                with suppress(OSError):
                    mapping.unlink(missing_ok=True)
            try:
                previous = naming_poll(destination, docker, directory, previous)
            except (OSError, ValueError, subprocess.SubprocessError):
                # Naming is optional. Fail closed and let the container permission expire.
                pass
            stop.wait(5)
    finally:
        # If cleanup fails or the host stops, readers reject the mapping after its expiry.
        with suppress(OSError):
            mapping.unlink(missing_ok=True)
            mapping.with_suffix(".tmp").unlink(missing_ok=True)


# --- Sleep prevention ---
def hold_awake(hold, state):
    """Hold a host idle-sleep assertion while Pi runs. Returns the caffeinate process."""
    if state == "running" and sys.platform == "darwin":
        if hold is not None and hold.poll() is None:
            return hold
        # -w ends caffeinate with this bridge, also when a SIGKILL skips the cleanup.
        return subprocess.Popen(["/usr/bin/caffeinate", "-i", "-w", str(os.getpid())])
    if hold is not None:
        hold.terminate()
        hold.wait()
    return None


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
    hold = None
    previous = None
    bridge_error = None
    started = time.monotonic()
    naming_stop = threading.Event()
    naming_thread = threading.Thread(
        target=naming_worker,
        args=(destination, docker, directory, naming_stop),
        daemon=True,
    )
    old_int = signal.signal(signal.SIGINT, lambda *_: None)
    old_term = signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    old_hup = signal.signal(signal.SIGHUP, hang_up)
    try:
        child = subprocess.Popen(
            interactive + ["-e", f"CMUX_PI_STATE_FILE={directory}/state"]
        )
        naming_thread.start()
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
                    # Before publish: sleep prevention must not depend on the cmux socket.
                    hold = hold_awake(hold, state)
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
        naming_stop.set()
        hold_awake(hold, "closed")
        if child is not None and child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=3)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
        if naming_thread.ident is not None:
            naming_thread.join()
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
