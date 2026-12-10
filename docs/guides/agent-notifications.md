# Desktop notifications and Herdr status from agents in the container

[`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), which starts every agent recipe, passes the host `TERM_PROGRAM` into the container:

```text
docker exec -it -u user -e TERM_PROGRAM ...
```

That flag is what makes Claude show a desktop notification when it finishes a turn. Pi needs an extension as well; see [Pi](#pi) below. Both send the notification as terminal output, so the host terminal must show OSC 777 notifications, as Ghostty does.

## Claude

Claude can send a notification on its own, by printing a special invisible sequence to the terminal. That sequence travels out of `docker exec`, and the host terminal shows it.

Claude only uses it when it thinks it is running in Ghostty. It checks two variables:

```js
isGhostty(){ return this.proc.env.TERM === "xterm-ghostty" || this.proc.env.TERM_PROGRAM === "ghostty" }
```

`docker exec` does not pass either one along, so inside the container both are empty, the check fails, and Claude decides it has no way to notify you. Passing `TERM_PROGRAM` in fixes it.

Two details:

- We pass `TERM_PROGRAM` but not `TERM`. The container does not have the `xterm-ghostty` terminal definition installed, so setting `TERM` to it would garble Claude's interface.
- We write `-e TERM_PROGRAM` with no value. Docker then copies whatever the host has, or leaves it unset if the host has nothing. A host terminal that does not set `TERM_PROGRAM=ghostty` gets no Claude notification.
- Herdr sets `TERM_PROGRAM=ghostty` in its terminals, so Claude also sends the sequence there. But Herdr shows no OSC 777 or OSC 9 notification, so in Herdr the [agent status](#agent-status-in-herdr) takes its place.

## Pi

Pi sends no notification of its own, in any terminal. It ships one as an example extension, `examples/extensions/notify.ts` in the npm package. The extension listens for `agent_settled`, the event Pi fires when a run is finished and will not continue on its own, and writes an OSC 777 sequence:

```js
process.stdout.write(`\x1b]777;notify;${title};${body}\x07`);
```

That is the same kind of terminal output Claude uses, so it travels out of `docker exec` the same way.

`just pi` loads the notification extension by naming its file. Fish finds the installed package from the `pi` executable. pnpm writes the executable as a shell shim that names its target in a `# cmd-shim-target=` line. npm writes a symlink, so fish resolves it when the shim line is not there:

```fish
pi --approve --extension (begin; string replace -rf '^# cmd-shim-target=' '' < (command -s pi); or path resolve (command -s pi); end | string replace -r '/dist/.*$' '/examples/extensions/notify.ts')
```

Do not use only `path resolve` for this lookup. A pnpm shim is not a symlink, so `path resolve` returns the shim itself and Pi tries to load the shim as an extension. Do not use `pnpm ls -g` either. If another package manager installed Pi, it returns no matching path and leaves `--extension` without a value.

Two differences from Claude:

- The extension does not check `TERM_PROGRAM`. It writes the sequence in every terminal. Terminals that do not know OSC 777 drop it, so there is nothing to see and nothing to clean up. `just pi` still passes `TERM_PROGRAM`, because Pi reads it to decide about images, true color and hyperlinks.
- Do not also put a copy of `notify.ts` in `~/.pi/agent/extensions/`. Pi would load both copies and send two notifications per turn.

## Agent status in Herdr

Herdr shows a status for each agent: `working`, `blocked`, `done` or `idle`. The `jump-attention` and `compact-agents` mods of the chezmoi repository use it. Herdr gets the status only from the program in the terminal, which reports it with the OSC 7501 sequence:

```text
ESC ] 7501 ; state=blocked:app=claude ESC \
```

The agents send this sequence themselves, so the sandbox adds nothing for it. Claude, Pi and Oh My Pi first send the query `ESC ] 7501 ; ? ESC \` and report only when the terminal replies. The report and the reply go through `docker exec -it` like other terminal output, so an agent in the container gets the same status in Herdr as an agent on the host.

| Agent    | Version | Seen in Herdr on 2026-12-10                                |
| -------- | ------- | ---------------------------------------------------------- |
| Claude   | 2.1.341 | `blocked` at a question prompt                             |
| Codex    | 0.174.0 | `idle`, `working`, `done`, and `blocked` at a start prompt |
| Pi       | 1.8.0   | `idle`, `working`, `done`                                  |
| Oh My Pi | 19.4.6  | `idle`, `working`, `done`                                  |

Herdr removes the status when the agent ends and the shell comes back to the foreground. In the Agents panel, `done` has the same gray circle as `idle`. At a start prompt, Codex reports `blocked` only in the `records` of `hc get`, and its `status` stays `null`.

Herdr posts a toast when an agent turns `blocked` or `done`, but only inside its window. For a macOS banner while you work in another app, the chezmoi repository has the `agent-notify` Herdr mod (`~/.config/herdr-app/mods/agent-notify/`).
