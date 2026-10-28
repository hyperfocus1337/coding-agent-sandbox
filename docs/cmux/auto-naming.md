# AI workspace and surface titles

[cmux integration](README.md) | [Pi lifecycle](pi-lifecycle.md) | [Troubleshooting](troubleshooting.md#missing-ai-titles)

## Enable naming

`just pi` explicitly loads [`scripts/cmux/pi-cmux-naming.ts`](../../scripts/cmux/pi-cmux-naming.ts) from `/workspaces/groups/agents/coding-agent-sandbox`, the sandbox repository in the container. No additional user extension or chezmoi apply is needed. Outside the cmux bridge, the naming extension registers no handlers.

Enable **Settings > Automation > Workspace Auto-Naming** in cmux and select **Automatic** or **Pi** as the naming agent. Other naming agents are not implemented for this container channel, so selecting one disables its title generation. A manually named workspace keeps its name but does not disable title generation for its tabs. cmux protects workspace and surface names separately when applying a title, so names you set yourself are not overwritten. Clear a tab's custom name to allow AI naming for that tab.

## Permission channel and privacy

A host worker probes `workspace.set_auto_title` every five seconds and writes a naming permission file with a 15-second expiry in the bridge's private container directory. The result file contains a generated title, a random naming identity, a revision, and the Pi session UUID. The host uses the UUID separately for the [session-to-surface mapping](pi-lifecycle.md#session-to-surface-mapping), including when AI naming is disabled. The container receives no workspace ID, surface ID, host socket, or credential. Missing permissions, an unsupported cmux API, and connection failures disable naming without terminal warnings.

After Pi settles, the extension uses the first two user messages and the last four user/assistant messages on the active branch, with each excerpt limited to 240 characters. It sends these excerpts through Pi's authenticated model API using the current model, with no tools or agent loop. It does not load another agent, execute project instructions, or export prompts, tool results, or transcript paths to the host. The model request uses the session's provider account and is separate from the main conversation.

## Timing and title application

Naming runs in the background, with a 60-second timeout and a minimum of 180 seconds between attempts, including failed attempts. Idle sessions without new work do not keep generating titles. New agent work, branch navigation, session replacement, and shutdown cancel pending work or invalidate its results. The host rejects oversized results and titles over 50 characters or containing non-printable characters, then rechecks live settings before application.

The host calls `workspace.set_auto_title` with the launcher's workspace and surface IDs, not the currently focused tab. It requests both the workspace and surface title, including a single-surface workspace. This differs from cmux's native hook default, which names the surface only when there are multiple surfaces. Lifecycle polling runs separately, so a slow naming request does not delay running/idle updates.

## Checks and validation

Run the extension checks from the sandbox repository root without a model request:

```bash
node scripts/test/pi-cmux-naming.mjs
```

Host API validation passed on cmux 0.65.2 (111), commit `9d01f956c`: live setting probes, workspace and surface title application, and manual-name protection for both targets. Use explicit surface IDs for live tests; a shell's `CMUX_SURFACE_ID` identifies its own tab, not another tab renamed in the UI. End-to-end AI generation still needs a new `just pi <project>` session on the host.
