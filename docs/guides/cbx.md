# cbx

`cbx` is a fish function that runs a coding agent in the sandbox of Docker Sandboxes and manages the sandbox. It is the counterpart of [`cas`](cas.md), which does the same for the devcontainer, and it keeps the command forms of `cas`. It is a front end to the `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just). `cbx -h` prints the commands. For the sandbox itself, see [docker-sandboxes.md](docker-sandboxes.md).

## Install

The function is [`host/fish/functions/cbx.fish`](../../host/fish/functions/cbx.fish), and its completions are [`host/fish/completions/cbx.fish`](../../host/fish/completions/cbx.fish). Both read this repository at `~/Repositories/agents/coding-agent-sandbox`, so clone it there. Then link the two files into your fish configuration:

```sh
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/functions/cbx.fish ~/.config/fish/functions/cbx.fish
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/completions/cbx.fish ~/.config/fish/completions/cbx.fish
```

| Tool   | Needed for                                               |
| ------ | -------------------------------------------------------- |
| `fish` | The function and its completions.                        |
| `just` | Every command: `cbx` runs the recipes of `sbx/mod.just`. |
| `sbx`  | The sandbox.                                             |
| `jq`   | The recipes that read the answers of `sbx`.              |
| `fzf`  | The pick of a project when you give none.                |

## Commands

`<agent>` is `claude`, `codex`, `pi` or `omp` (Oh My Pi). The agents run without approval prompts.

| Command                                       | Does                                                                       |
| --------------------------------------------- | -------------------------------------------------------------------------- |
| `cbx <agent> [<project>]`                     | Run the agent in the project, or in one picked with fzf.                   |
| `cbx resume <agent> [<project>]`              | Continue the newest session of the project, or of one picked with fzf.     |
| `cbx resume <agent> <session-id> [<project>]` | Resume one session by id. Only Claude can leave out the project.           |
| `cbx projects`                                | List the project keys.                                                     |
| `cbx cd [<path>]`                             | Open fish in the sandbox, in a project or in the current folder.           |
| `cbx top [--sessions \| --htop \| --ps]`      | Watch the agents, the sessions or the processes in the sandbox.            |
| `cbx --start`                                 | Create the sandbox when it does not exist, and start it.                   |
| `cbx --restart`                               | Stop the sandbox and start it.                                             |
| `cbx --recreate`                              | Remove the sandbox and create a new one, with the current mounts and kit.  |
| `cbx --stop`                                  | Stop the sandbox. It holds its memory until then: no session is necessary. |

`shell` and `enter` are other names for `cd`, and `--up` is another name for `--start`. `SBX_NAME` names another sandbox, as it does for the recipes.

## Projects

The projects are those of `cas`, with the same keys: each git repo in a group mount, such as `acme/renovate`, and each project mount, such as `chezmoi`. Name a project by its repo, by `org/repo`, by a path, or by `.` inside it. A name that two repos share is refused, with both keys. A subfolder of a project needs its path, for example `cbx cd ./src`.

The sandbox mounts each project at its path on the Mac, so `cbx` gives the agent that path. [`scripts/sbx/projects.sh`](../../scripts/sbx/projects.sh) reads the mounts from the compose override and looks for the repos on the Mac. So the list needs no sandbox, and it shows a mount that was added after the sandbox was created. `cbx` refuses to start an agent in such a folder, and `cbx --recreate` mounts it.

`cbx` has no `add` and no `rename`, because `sbx` takes the folders of a sandbox only when it creates one. Change the mounts with `cas`, then create the sandbox again:

```sh
cas add ~/Repositories/acme --no-restart
cbx --recreate
```

## Stop, restart and recreate

These commands end the turns that run. So each one lists the agent sessions first: the Claude sessions with the command that resumes each, and the other agents with their folder. Then it asks. When no session runs, `--stop` and `--restart` do not ask.

`--recreate` always asks, because the disk of the sandbox goes. The project folders and the shared folders of the agents are on the Mac, so they stay. The packages that were installed in the sandbox and the images of its Docker go.

## Differences from cas

| Subject                           | `cas`                                 | `cbx`                                                   |
| --------------------------------- | ------------------------------------- | ------------------------------------------------------- |
| A command for a stopped runtime   | Asks, then starts the container.      | Starts the sandbox, with no question.                   |
| `cd` without a path               | Starts in `/workspaces`.              | Starts in the current folder.                           |
| Claude by id without a project    | Starts in `/workspaces`.              | Starts in the current folder.                           |
| The resume command in a Herdr tab | Starts with `cas resume`.             | Starts with `cbx resume`. See [Herdr](#herdr).          |
| After a stop                      | Copies the Claude resume commands.    | Prints them only.                                       |
| Help                              | `cas <command> --help` for a command. | One text, `cbx -h`.                                     |
| `transcript`                      | Copies a session to the other side.   | Not in `cbx`.                                           |
| `projects --table` and `--group`  | The mounts and their state.           | Not in `cbx`. The views of `cas` show the same mounts.  |
| `top --stats`                     | `docker stats` of the container.      | Not in `cbx`. A sandbox is not a container of the host. |

## Herdr

`cbx` gives [`exec.sh`](../../scripts/agents/exec.sh) the resume command of each session, as `cas` does, and `exec.sh` keeps it in the label of the Herdr tab. See [agent-resume.md](agent-resume.md). The `reopen-tab` mod of coding-agent-config runs only a label that starts with `cas resume `. So a reopened tab does not get back into a `cbx` session until the mod also accepts `cbx resume `.

## Change the function

- Keep each helper in `functions/cbx.fish` with the prefix `_cbx_`, for the reason that [host/fish/README.md](../../host/fish/README.md) gives.
- A new command needs three places: the list of known commands in the preflight, the `switch` that runs it, and `_cbx_usage`. Add it to the completions and to this guide too.
- After a change, run [`scripts/test/cbx-resume.sh`](../../scripts/test/cbx-resume.sh) from the repository root. It needs no sandbox. The recipes have their tests in [`scripts/test/sbx.py`](../../scripts/test/sbx.py).
