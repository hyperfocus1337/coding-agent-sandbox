# Workaround for Herdr on a phone

The Herdr app of a phone does not show the sessions of the sandbox core. This page describes the SSH server that works around the bug, and how to remove it after a fix.

## Cause

The Mac reaches the machine `sbx` with a `--via` command, and the desktop app shows its terminals. The phone app reads each machine only over SSH, and does not show a `--via` machine that the Mac knows ([herdr-app#1702](https://github.com/herdrdev/herdr-app/issues/1702)). The sandbox has no SSH server. So the place where a session starts decides whether the phone shows it:

| Start of the session                                                          | Core    | On the phone without the workaround |
| ----------------------------------------------------------------------------- | ------- | ----------------------------------- |
| `cbx claude` in a tab of a space on the Mac                                   | Mac     | Yes                                 |
| A tab of a space on the machine `sbx`, or `hc run` of an agent in the sandbox | Sandbox | No                                  |

For one session, no server is necessary: run `hc attach sbx/<terminal>` in a tab on the Mac, and the phone shows that tab. `hc ls --table` lists the terminals.

## How it works

[`sshd.sh`](../../scripts/sbx/run/sshd.sh) makes the sandbox a machine of its own for the phone:

```text
phone, over Tailscale -> Mac, port 22   -> core of the Mac
phone, over Tailscale -> Mac, port 2222 -> sshd.sh -> herdr.sh -> core of the sandbox
```

The SSH server runs on the Mac and listens only on its Tailscale address. It sends each command into the sandbox through `herdr.sh`, so the sandbox needs no SSH server and no published port, and a stopped sandbox stays stopped. The server accepts each key in `~/.ssh/authorized_keys` of the Mac, and such a key gives a shell in the sandbox.

The launchd agent `local.hyperfocus.sbx-sshd` keeps the server running. Its source is `private_Library/LaunchAgents/local.hyperfocus.sbx-sshd.plist` in the chezmoi repository, `~/.local/share/chezmoi`, and `chezmoi apply` writes it to `~/Library/LaunchAgents/` and loads it. Without the agent, run `just sbx sshd`.

## Set up the phone

The phone already has the Mac as a machine, so its SSH key is in `~/.ssh/authorized_keys`. Add a second machine in the app:

| Field | Value                                                    |
| ----- | -------------------------------------------------------- |
| Host  | The Tailscale address of the Mac, from `tailscale ip -4` |
| Port  | `2222`                                                   |
| User  | The user name on the Mac                                 |

When the app shows a host key, compare it with this fingerprint:

```sh
ssh-keygen -lf ~/.local/state/coding-agent-sandbox-sshd/host_ed25519.pub
```

On 2026-12-25 the server listened and refused a login without a key, and its forced command listed the terminals of the sandbox core. The phone logged in with its key.

## Troubleshooting

The server writes its log, with each refused login, to `~/Library/Logs/sbx-sshd.error.log`. When Tailscale does not run, the server cannot start, and launchd tries again after 60 seconds. Restart the server after a change of the script or of the Tailscale address:

```sh
launchctl kickstart -k gui/$(id -u)/local.hyperfocus.sbx-sshd
```

## Upstream state

Remove the workaround when the phone app shows the sessions of a `--via` machine. The state on 2026-12-25:

| Link                                                                | State | Relation                                                                                                   |
| ------------------------------------------------------------------- | ----- | ---------------------------------------------------------------------------------------------------------- |
| [herdr-app#1702](https://github.com/herdrdev/herdr-app/issues/1702) | Open  | The bug. It has no linked pull request and no reply of a maintainer.                                       |
| [herdr-app#870](https://github.com/herdrdev/herdr-app/issues/870)   | Open  | SSH jump hosts in the phone app. Related, but no fix: the sandbox has no SSH server to jump to.            |
| [herdr-app#2081](https://github.com/herdrdev/herdr-app/pull/2081)   | Open  | A pull request for remote cores over SSH and Docker. Related, but no fix: it changes only the desktop app. |

Our [comment on the bug](https://github.com/herdrdev/herdr-app/issues/1702#issuecomment-8068413021) has the test results, and a version of this workaround for other containers.

Print the state of the bug, and the pull requests that close it:

```sh
gh issue view 1702 --repo herdrdev/herdr-app --json state,closedByPullRequestsReferences
```

## Remove the workaround

When the bug is closed, update the phone app and remove the machine with port 2222 from it. Start a session in the sandbox with `hc run`. If the phone shows it, do these steps:

1. Unload the agent: `launchctl bootout gui/$(id -u)/local.hyperfocus.sbx-sshd`.
2. Delete `~/Library/LaunchAgents/local.hyperfocus.sbx-sshd.plist`, its source `private_Library/LaunchAgents/local.hyperfocus.sbx-sshd.plist` in the chezmoi repository, and `~/.local/state/coding-agent-sandbox-sshd`.
3. Delete `scripts/sbx/run/sshd.sh`, `scripts/test/sshd.py`, and the recipe `sshd` in `sbx/mod.just`.
4. Delete this page and the links to it: `rg -n "sshd|workaround.md" docs sbx scripts` finds them.
