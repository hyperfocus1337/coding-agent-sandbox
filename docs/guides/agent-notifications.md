# Desktop notifications from agents in the sandbox

`just sbx run` starts each agent through [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), which passes the `TERM_PROGRAM` of the host terminal into the sandbox:

```text
sbx exec -it -e TERM_PROGRAM=<value of the host terminal> ...
```

That flag is what makes Claude show a desktop notification when it finishes a turn. Pi needs an extension as well; see [Pi](#pi) below. Both send the notification as terminal output, so the host terminal must show OSC 777 notifications, as Ghostty does.

## Claude

Claude can send a notification on its own, by printing a special invisible sequence to the terminal. That sequence travels out of `sbx exec`, and the host terminal shows it.

Claude only uses it when it thinks it is running in Ghostty. It checks two variables:

```js
isGhostty(){ return this.proc.env.TERM === "xterm-ghostty" || this.proc.env.TERM_PROGRAM === "ghostty" }
```

`sbx exec -it` gives the program `TERM=xterm-256color`, also when the host terminal has `xterm-ghostty`, in a check on 2026-12-14. So the `TERM` part of the check never matches in the sandbox, and `TERM_PROGRAM` decides.

Three details:

- `exec.sh` passes `TERM_PROGRAM` but not `TERM`. The image does not have the `xterm-ghostty` terminal definition, so a `TERM` with that value would garble Claude's interface.
- `exec.sh` names the value of the host terminal itself, so the result does not depend on what `sbx exec` passes on. A host terminal that does not set `TERM_PROGRAM=ghostty` gets no Claude notification.
- Herdr sets `TERM_PROGRAM=ghostty` in its terminals, so Claude also sends the sequence there. But Herdr shows no OSC 777 or OSC 9 notification, so in Herdr the agent status of Herdr takes its place.

## Pi

Pi sends no notification of its own, in any terminal. It ships one as an example extension, `examples/extensions/notify.ts` in the npm package. The extension listens for `agent_settled`, the event Pi fires when a run is finished and will not continue on its own, and writes an OSC 777 sequence:

```js
process.stdout.write(`\x1b]777;notify;${title};${body}\x07`);
```

That is the same kind of terminal output Claude uses, so it travels out of `sbx exec` the same way.

`just sbx run pi` loads the notification extension by naming its file ([`scripts/sbx/run/run.sh`](../../scripts/sbx/run/run.sh)). Fish, in the sandbox, finds the installed package from the `pi` executable. pnpm writes the executable as a shell shim that names its target in a `# cmd-shim-target=` line. npm writes a symlink, so fish resolves it when the shim line is not there:

```fish
pi --approve --extension (begin; string replace -rf '^# cmd-shim-target=' '' < (command -s pi); or path resolve (command -s pi); end | string replace -r '/dist/.*$' '/examples/extensions/notify.ts')
```

Do not use only `path resolve` for this lookup. A pnpm shim is not a symlink, so `path resolve` returns the shim itself and Pi tries to load the shim as an extension. Do not use `pnpm ls -g` either. If another package manager installed Pi, it returns no matching path and leaves `--extension` without a value.

Two differences from Claude:

- The extension does not check `TERM_PROGRAM`. It writes the sequence in every terminal. Terminals that do not know OSC 777 drop it, so there is nothing to see and nothing to clean up. `exec.sh` still passes `TERM_PROGRAM`, because Pi reads it to decide about images, true color and hyperlinks.
- Do not also put a copy of `notify.ts` in `~/.pi/agent/extensions/`. Pi would load both copies and send two notifications per turn.

## Check

`sbx exec -it` passes an OSC 777 sequence on unchanged, in a check on 2026-12-13. Ghostty showed the banner for a test sequence from `sbx exec -it` on the same day, after macOS allowed notifications for Ghostty. See [docs/sandboxes](../sandboxes/README.md#sessions) for the other functions of a session.

The same `exec.sh` starts the agents of the devcontainer, with `docker exec`. The coding-agent-container repository has that guide.
