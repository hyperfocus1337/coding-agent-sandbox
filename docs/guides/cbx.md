# cbx

`cbx` is a fish function that runs a coding agent in the sandbox of Docker Sandboxes and manages the sandbox. It keeps the command forms of `cas`, which does the same for the devcontainer of the coding-agent-container repository. It is a front end to the `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just). `cbx -h` prints the commands, and `cbx <command> --help` prints the details of one. For the sandbox itself, see [docs/sandboxes](../sandboxes/README.md).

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
| `fd`   | The pick of a folder for `cbx add`.                      |

## Commands

`<agent>` is `claude`, `codex`, `pi`, `omp` (Oh My Pi) or `freehand`. The agents run without approval prompts.

| Command                                             | Does                                                                             |
| --------------------------------------------------- | -------------------------------------------------------------------------------- |
| `cbx <agent> [<project>]`                           | Run the agent in the project, or in one picked with fzf.                         |
| `cbx resume <agent> [<project>]`                    | Continue the newest session of the project, or of one picked with fzf.           |
| `cbx resume <agent> <session-id> [<project>]`       | Resume one session by id. Only Claude can leave out the project.                 |
| `cbx projects [--table \| --group]`                 | List the project keys, or the mounts with their state.                           |
| `cbx add [group \| project] [<path>]`               | Add a folder to the mounts, then offer a new sandbox.                            |
| `cbx rename <project> <new-name>`                   | Rename the folder of a repo or of a mount on the Mac.                            |
| `cbx cd [<path>]`                                   | Open fish in the sandbox, in a project or in the current folder.                 |
| `cbx transcript <pattern>`                          | Copy the session whose transcript holds the pattern to `/tmp` on the other side. |
| `cbx top [--sessions \| --htop \| --ps \| --stats]` | Watch the agents, the sessions, the processes or the microVM.                    |
| `cbx --start`                                       | Create the sandbox when it does not exist, and start it.                         |
| `cbx --restart`                                     | Stop the sandbox and start it.                                                   |
| `cbx --recreate`                                    | Remove the sandbox and create a new one, with the current mounts and kit.        |
| `cbx --stop`                                        | Stop the sandbox. It holds its memory until then: no session is necessary.       |

`shell` and `enter` are other names for `cd`, and `--up` is another name for `--start`. `SBX_NAME` names another sandbox, as it does for the recipes.

## Projects

The projects have the keys that `cas` uses: each git repo in a group mount, such as `acme/renovate`, and each project mount, such as `chezmoi`. Name a project by its repo, by `org/repo`, by a path, or by `.` inside it. A name that two repos share is refused, with both keys. A subfolder of a project needs its path, for example `cbx cd ./src`.

The sandbox mounts each project at its path on the Mac, so `cbx` gives the agent that path. [`scripts/sbx/setup/host/projects.sh`](../../scripts/sbx/setup/host/projects.sh) reads the mounts from the mount list, `sbx/mounts.yml`, and looks for the repos on the Mac. So the list needs no sandbox, and it shows a mount that was added after the sandbox was created. `cbx` refuses to start an agent in such a folder, and `cbx --recreate` mounts it.

### Mounts

`cbx projects --table` shows one row for each mount: kind, name, state, number of repos and folder on the Mac. `--group` shows each mount as a heading, with its projects below it. Both read the mount list and compare it with the sandbox, and they need no running sandbox.

| State      | Meaning                                                                                    |
| ---------- | ------------------------------------------------------------------------------------------ |
| `mounted`  | The sandbox mounts the folder.                                                             |
| `pending`  | The mount is in the mount list, and the sandbox does not have it. A new sandbox mounts it. |
| `missing`  | The folder on the Mac is gone.                                                             |
| `unlisted` | The sandbox mounts the folder, and the mount list does not have it.                        |

### Add and rename

`sbx` takes the folders of a sandbox only when it creates one. So `cbx add` writes the mount to the mount list, and then runs `cbx --recreate`, which asks first. `--no-recreate` writes the mount only. A folder that the sandbox mounts already needs nothing, and `cbx add` asks nothing.

```sh
cbx add ~/Repositories/acme
cbx add project ~/notes --no-recreate
```

| Form                       | Mounts                                                                                              |
| -------------------------- | --------------------------------------------------------------------------------------------------- |
| `cbx add group [<org>]`    | The org folder under `~/Repositories`, with each repo in it. Without an org, you pick one with fzf. |
| `cbx add project [<path>]` | The folder itself. Without a path, you pick a repo that no mount shows.                             |
| `cbx add [<path>]`         | A group for a path under `~/Repositories`, a project for each other path.                           |

`cbx rename <project> <new-name>` renames the folder on the Mac. It shows the old and the new path, lists the agents that run in the folder, and asks. A repo in a group needs nothing more, because the sandbox shows the new name at once. A mount, such as the group `acme`, also gets its new name in the mount list, and then `cbx --recreate` runs. `cbx rename` refuses a rename that moves this repository, see [Move the repository](../sandboxes/folders.md#move-the-repository).

The devcontainer of the coding-agent-container repository has its own list, the compose override. A mount that `cbx` adds or renames does not change that file, so make the same change there for `cas`. `cbx` runs the recipes `just add-project` and `just rename-project` for the change, which call no Docker.

## Stop, restart and recreate

These commands end the turns that run. So each one lists the agent sessions first: the Claude sessions with the command that resumes each, and the other agents with their folder. Then it asks. When no session runs, `--stop` and `--restart` do not ask. After a yes, the commands that resume the Claude sessions are on the clipboard, one for each line.

`--recreate` always asks, because the disk of the sandbox goes. The project folders and the shared folders of the agents are on the Mac, so they stay. The packages that were installed in the sandbox and the images of its Docker go. The scratch files of the agents in `/tmp` go too: for a sandbox that runs, `--recreate` shows the size and the newest entries of these folders before it asks, and `just sbx scratch` shows them at any time. The new sandbox gets the agent config of coding-agent-config again, see [The agent config in a new sandbox](../sandboxes/folders.md#the-agent-config-in-a-new-sandbox).

With a template of a registry, `--recreate` gets the template into `sbx` before it asks, so the sandbox is not missing for the time of a pull. See [The template of GHCR](../sandboxes/template.md#the-template-of-ghcr).

## Differences from cas

| Subject                                         | `cas`                                                 | `cbx`                                                                             |
| ----------------------------------------------- | ----------------------------------------------------- | --------------------------------------------------------------------------------- |
| A command for a stopped runtime                 | Asks, then starts the container.                      | Starts the sandbox, with no question.                                             |
| `cd` without a path                             | Starts in `/workspaces`.                              | Starts in the current folder.                                                     |
| Claude by id without a project                  | Starts in `/workspaces`.                              | Starts in the current folder.                                                     |
| A name with a subfolder, such as `renovate/src` | Resolves it.                                          | Refuses it. Give the path, for example `./src`.                                   |
| The resume command in a Herdr tab               | Starts with `cas resume`.                             | Starts with `cbx resume`. See [Herdr](#herdr).                                    |
| `add`, and `rename` of a mount                  | Restarts the container. `--no-restart` prevents that. | Creates the sandbox again, which removes its disk. `--no-recreate` prevents that. |
| `rename` of a group                             | Takes `groups/<org>`.                                 | Takes the name of the group.                                                      |
| `projects --table`                              | A pending mount has no repo count.                    | A pending mount has its repo count, from the Mac.                                 |
| `transcript`                                    | Copies between the Mac and the container.             | Copies between the Mac and the sandbox.                                           |
| `top --stats`                                   | `docker stats` of the container.                      | `vmstat` in the sandbox: `sbx` has no command for the load of a sandbox.          |

## Herdr

`cbx` gives [`exec.sh`](../../scripts/agents/exec.sh) the resume command of each session, as `cas` does, and `exec.sh` keeps it in the label of the Herdr tab. See [agent-resume.md](agent-resume.md). The `reopen-tab` mod of coding-agent-config runs a label that starts with `cas resume ` or `cbx resume `, so a reopened tab gets back into its `cbx` session.

## Change the function

- Keep each helper in `functions/cbx.fish` with the prefix `_cbx_`, for the reason that [host/fish/README.md](../../host/fish/README.md) gives.
- A new command needs four places: the list of known commands in the preflight, the `switch` that runs it, `_cbx_usage` and `_cbx_help`. Add it to the completions and to this guide too.
- After a change, run [`scripts/test/cbx-resume.sh`](../../scripts/test/cbx-resume.sh) from the repository root. It needs no sandbox. The recipes have their tests in [`scripts/test/sbx.py`](../../scripts/test/sbx.py).
