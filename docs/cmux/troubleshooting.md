# Troubleshooting cmux

[cmux integration](README.md) | [Notifications](notifications.md) | [Pi lifecycle](pi-lifecycle.md) | [AI naming](auto-naming.md)

## Missing notifications

The whole chain has to start in a cmux terminal on the host. Run `just claude` or `just pi` from a normal terminal, or the VS Code terminal, and you get no notification, and nothing inside the container can fix that.

Check the host shell where you launch the recipe:

```bash
env | grep -i cmux # expect CMUX_SURFACE_ID, CMUX_SOCKET_PATH, ...
echo $TERM_PROGRAM # expect ghostty
```

No output means you are not in cmux. Open a cmux pane and run the recipe there.

Do not add a `cmux notify` hook to your host `~/.claude/settings.json` to try to make up for this. cmux merges your hooks with its own instead of replacing them, so your hook and its hook both fire and you get two notifications for every turn on the host. For Pi, do not install a second copy of the example notification extension; see [Pi notifications](notifications.md#pi).

## Missing lifecycle state

Apply the `cmux-state` extension from `coding-agent-config` inside the container with `just chezmoi`, then start a new `just pi <project>` session from the host. An existing session does not gain the launcher's state channel through `/reload` alone. Check the [host prerequisites and authentication](pi-lifecycle.md#setup-and-authentication) if state is still missing.

Temporary Docker read and socket failures retry silently. An unresolved state error is reported after Pi exits, not over its terminal UI. See [errors and cleanup](pi-lifecycle.md#errors-and-cleanup) for stale indicators and process termination limits.

## Missing AI titles

- Enable **Workspace Auto-Naming** and select **Automatic** or **Pi** in cmux settings.
- A manually assigned workspace name stays unchanged but does not block AI tab titles. Clear a manually assigned tab name if you want AI naming for that tab.
- Start a new host-launched session so `just pi` loads the naming extension.
- Allow Pi to settle. A naming request can take up to 60 seconds; subsequent attempts have a 180-second cooldown.
- During host API tests, use the ID of the surface you renamed. The shell's `CMUX_SURFACE_ID` points to its own tab, which can differ from the renamed tab.

See [AI naming](auto-naming.md) for permission expiry, privacy, request limits, and validated host API behavior.
