# Herdr and the container

The agent image has herdr-core (`hc`). With it, an agent can start terminals in the container, and a Herdr on the host can add the container as a machine. This guide covers that machine setup, what the container can then do on the host, and the agent status that Herdr shows. Two `exec.sh` features also use Herdr: the [resume label](agent-resume.md) of a tab, and the session probe that [keeps the Mac awake](agent-sleep.md).

## Add the container as a machine

Run this on the host:

```sh
hc machine add --via 'docker exec -i -u user coding-agent-sandbox-devcontainer sh -c'
```

The host Herdr then starts a core in the container and connects to it. Three mounts of [`.devcontainer/docker-compose.yml`](../../.devcontainer/docker-compose.yml) keep the core usable:

| Mount                             | Source                                                      | Purpose                                                                                                            |
| --------------------------------- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `~/.config/herdr-core`, read-only | [`config/herdr-core/`](../../config/herdr-core/config.toml) | New terminals and recovery start fish, as `just cd` does. The login shell of `user` is bash.                       |
| `~/.local/state/herdr-core`       | Volume `coding-agent-sandbox-herdr-core-state`              | Keeps the identity of the core in `default/core.json`, so the machine reconnects after the container is recreated. |
| `/etc/machine-id`, read-only      | [`config/machine-id`](../../config/machine-id)              | Keeps the machine id that the core compares with the one in `core.json`. Each image build makes a new id.          |

Without the state volume, a recreated container gets a new identity, and the host Herdr refuses it with "a different core answers there". With the volume, the machine reconnected within 5 seconds in a test. The volume is external, so `just init-volumes` must create it before you recreate a container that was made without it.

Without the fixed machine id, the core of a container from a newer image logs "this disk came from another machine: a new identity, its terminals forgotten", and the host Herdr refuses it in the same way. This occurred on 2026-12-10 after an image update. To repair it, run `hc machine rm sandbox` and add the machine again.

## Environment of the terminals

herdr-core does not give its terminals the environment of the process that started it. It takes the environment from a login shell that starts empty, which has only `HOME` and `PATH`. The image `ENV` values and the `environment:` values of compose were thus missing: without `CLAUDE_CONFIG_DIR`, Claude showed its first-run setup, and without `MISE_CONFIG_DIR`, each hook failed with "No version is set for shim: node".

[`entrypoint.sh`](../../scripts/image/entrypoint.sh) therefore writes the container environment to `/etc/profile.d/10-container-env.sh` at each container start. Each line sets a variable only when it is unset, so a value from `docker exec -e` stays. A core reads the file only when it starts from a stopped state, which is the case after the container is recreated. A running core keeps its environment, also through `hc server restart`.

## Start an agent session in the container

Checked on 2026-12-10 with `hc` 0.1.23, Claude 2.1.341, Codex 0.175.0, Pi 1.8.0 and Oh My Pi 19.4.11. The launcher is the session that runs the command. `<space>` is the id of a space on the machine, from `herdr-app ls` without the `sandbox/` prefix.

| Launcher             | Tab in the Herdr window | Command                                                                                                  |
| -------------------- | ----------------------- | -------------------------------------------------------------------------------------------------------- |
| Session on the host  | No                      | `hc run --bg --on sandbox --name fix --cwd /workspaces/projects/example claude "<task>"`                 |
| Session on the host  | Yes                     | `herdr-app do tab.new --space sandbox/<space> --folder /workspaces/projects/example --argv '["claude"]'` |
| Session in container | No                      | `hc run --bg --name fix --cwd /workspaces/projects/example claude "<task>"`                              |
| Session in container | Yes                     | The command above with `--label herdr.space=<space>`                                                     |

- Each of the four commands also starts Codex, Pi and Oh My Pi. Put `codex --no-daemon`, `pi` or `omp` in the place of `claude`. Without `--no-daemon`, the commands of Codex run outside `hc`.
- A session without a tab shows in the Agents panel as a row under its launcher, with a tree line and its name. A host launcher reaches it as `sandbox/t7` or `sandbox/<name>`. A name without the machine is not found.
- The new session reports to its launcher with `hc send <parent>`. `hc get $HC_TERMINAL_ID` gives the parent address, which for a host launcher is `<host name>/t7`.
- A `herdr.space` label with the id of a host space does not put the terminal in that space. Herdr makes a new space on the machine instead.
- `herdr-app` is not in the container, so a session in the container can open a tab only with the label.
- `herdr-app do tab.new` shows the tab at once. Add `--focus false` to keep the shown tab.
- A session ends when its launcher ends, unless it started with `--outlive-parent` or `--no-parent`. This is also true for a session in the container with a launcher on the host.
- When a session ends or waits for a permission, `hc` types a note into its launcher, such as `<hc>t7 fix exited (signal 1). Read: hc read t7</hc>` or `<hc>sandbox/t7 fix is blocked (permission). See: hc read sandbox/t7</hc>`. The note reaches a launcher on the host and a launcher in the container.
- `herdr-app do tab.close` ends the session of the tab. The agent keeps its saved session, so you can resume it by hand, for example with `codex resume --last` in the same folder.
- The `reopen-tab` mod of the chezmoi repository reopens a closed Claude tab on the machine with `--resume <session id>`, without the first task of the tab. A session without a tab has no tab to reopen.
- These sessions do not go through `exec.sh`, so they have no [resume label](agent-resume.md) and do not [keep the Mac awake](agent-sleep.md).

## Security

When a host Herdr adds the container as a machine, a process in the container gets this access to the host core. Checked with `hc` 0.1.23 on 2026-12-10:

| Host terminal                                  | `get`, `read`, `send`, `wait` | `label` and other commands |
| ---------------------------------------------- | ----------------------------- | -------------------------- |
| Started a terminal in the container (a parent) | Allowed                       | Denied                     |
| Other terminals                                | Denied                        | Denied                     |

So the container cannot change a label, such as the [resume label](agent-resume.md), but an agent in the container can read the screen of a parent terminal and type into it. A parent keeps this access after its container terminal ends. A terminal started with `hc run --on <machine> --no-parent` gives its host terminal no parent role, so the container cannot reach that host terminal. Use `--no-parent`, or start container terminals only from a host terminal that you accept this access for.

## Agent status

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

## Not tested yet

Postponed on 2026-12-10. Remove a row when its check passes, and record a failure in the section that it belongs to.

| Open check                                                                  | How to check                                                                                                                                                                                                                                           |
| --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| The machine reconnects after a real image update, with the fixed machine id | After Watchtower recreates the container from a new build, `hc machine ls` shows `connected`, and `default/core.log` in the state volume has no "this disk came from another machine" line. A recreate on the same image kept the machine `connected`. |
| A session started through `hc` while the Mac sleeps                         | These sessions do not go through `exec.sh`, so nothing keeps the Mac awake. Close the lid during a long turn and check whether the turn continued.                                                                                                     |
| The container core after an update of `hc` on the host                      | Run `hc update` on the host, then `hc machine ls`. If the versions differ, try `hc machine update sandbox`. The image has the `hc` version of its build day.                                                                                           |
