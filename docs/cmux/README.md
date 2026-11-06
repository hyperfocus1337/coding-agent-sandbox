# cmux integration

The sandbox connects agents inside the devcontainer to the host [cmux](https://cmux.com) terminal. Start `just claude` or `just pi <project>` from a cmux pane on the host. Terminal notifications, Pi lifecycle indicators, and AI titles use separate channels.

| Page                                      | Covers                                                                    |
| ----------------------------------------- | ------------------------------------------------------------------------- |
| [Notifications](notifications.md)         | Claude's built-in notifications, Pi's OSC extension, and package lookup   |
| [Pi lifecycle](pi-lifecycle.md)           | Host bridge, state polling, authentication, cleanup, and checks           |
| [AI naming](auto-naming.md)               | Settings, container-side generation, privacy, limits, and host validation |
| [Resume after a cmux quit](resume.md)     | The resume command of a surface, when it stays, and the one approval      |
| [Troubleshooting](troubleshooting.md)     | Missing notifications, state indicators, and titles                       |
| [Maintenance and removal](maintenance.md) | Upstream review triggers, replacement checks, and adapter removal         |

## Why native hooks do not connect automatically

On the host, cmux handles Claude Code with `cmux-claude-wrapper`. It is a fake `claude` on your `PATH` that starts the real one with extra hooks, and one of those hooks sends the notification by running `cmux`.

That does not work automatically for `just claude`:

- The fake `claude` is on the host. We run `docker exec ... claude`, which finds the container's `claude` instead.
- The hooks need a connection to the host cmux app. Installing a CLI in the container does not provide that connection.
- cmux provides Linux `cmuxd-remote` binaries and an authenticated CLI relay for cmux-managed SSH/Mosh workspaces. Our local `docker exec` launcher does not set up that relay. Direct host socket access also depends on cmux's access policy and is not passed into the container.

See upstream's [remote relay documentation](https://github.com/manaflow-ai/cmux/blob/main/daemon/remote/README.md) for the supported remote transport and its authorization rules.

## Scope and limits

Terminal notifications alone do not make cmux recognize agents running in the container. `just pi` also uses a [host-side lifecycle bridge](pi-lifecycle.md) and a separate [naming extension](auto-naming.md). The bridge reports running and idle state, but it does not show tool events in the Feed, or register a PID for hibernation. [`exec.sh`](resume.md) restores the session of a surface after a cmux quit.

The bridge does not call `cmux hooks pi`: those hooks also save host session-restore data, which would refer to Pi session files and processes inside the container. Installing a `cmux` binary in the container does not connect it to the host app. Completion notifications remain independent of the bridge.
