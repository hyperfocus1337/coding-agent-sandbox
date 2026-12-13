# cas

`cas` is a fish function that runs a coding agent in the devcontainer and manages the container and its mounts. It is a front end to the `Justfile` recipes. It adds fzf pickers, a question before each action that stops agent sessions, and the resume command that a Herdr tab keeps. `cas -h` prints the commands, and `cas <command> --help` prints the details of one command.

## Install

The function is [`host/fish/functions/cas.fish`](../../host/fish/functions/cas.fish), and its completions are [`host/fish/completions/cas.fish`](../../host/fish/completions/cas.fish). Both read this repository at `~/Repositories/agents/coding-agent-sandbox`, so clone it there. Then link the two files into your fish configuration:

```sh
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/functions/cas.fish ~/.config/fish/functions/cas.fish
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/completions/cas.fish ~/.config/fish/completions/cas.fish
```

A link keeps one copy of each file, so a `git pull` here also updates the function.

| Tool     | Needed for                                                                        |
| -------- | --------------------------------------------------------------------------------- |
| `fish`   | The function and its completions.                                                 |
| `just`   | Every command: `cas` runs the recipes of the `Justfile`.                          |
| `docker` | The container. The message for a daemon that does not answer names OrbStack.      |
| `fzf`    | The pick of a project when you give none.                                         |
| `fd`     | The candidates of `cas add`, in the pick and in the completions.                  |
| `pbcopy` | The copy of the Claude resume commands to the clipboard after a stop. macOS only. |

The pickers of `cas add` pass `$fzf_dir_opts` to fzf and `$fzf_fd_excludes` to fd when your fish configuration sets these variables. Without them, the pickers work with the defaults of both tools.

## Commands

`<agent>` is `claude`, `codex`, `pi` or `omp` (Oh My Pi). The agents run without approval prompts.

| Command                                             | Does                                                                                     |
| --------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `cas <agent> [<project>]`                           | Run the agent in the project, or in one picked with fzf.                                 |
| `cas resume <agent> [<project>]`                    | Continue the newest session of the project, or of one picked with fzf.                   |
| `cas resume <agent> <session-id> [<project>]`       | Resume one session by id. Only Claude can leave out the project.                         |
| `cas transcript <pattern>`                          | Copy the session whose transcript holds the pattern to `/tmp` on the other side.         |
| `cas projects [--table \| --group]`                 | List the project keys, the mounts as a table, or each mount with its projects.           |
| `cas add [group \| project] [<path>]`               | Mount an org as a group or one dir as a project, then restart the container to apply it. |
| `cas rename <project> <name>`                       | Rename a repo in a group, or a mount on the host and in the compose override.            |
| `cas cd [<path>]`                                   | Open fish in the container, in `/workspaces` or in the path (aliases: `shell`, `enter`). |
| `cas top [--sessions \| --htop \| --ps \| --stats]` | Show the CPU and memory of the agents, live, or the view that the flag names.            |
| `cas --start`                                       | Start the container (alias: `--up`).                                                     |
| `cas --restart`                                     | Apply changes to the compose files and restart the container.                            |
| `cas --recreate`                                    | Delete the container and start a new one.                                                |
| `cas --stop`                                        | Stop the container.                                                                      |

`add` and `rename` take `--no-restart`. It edits the mount only, and the change applies on the next `--start`, `--restart` or `--recreate`.

## Projects

Name a project by its repo, by `org/repo`, by a path that ends in it, or by `.` inside it. See [Naming a project](mounting-projects.md#naming-a-project). `cas` resolves `.` and `..` in your shell first, so `cas claude .` in `~/Repositories/acme/renovate` runs Claude in the project `acme/renovate`. The same is true for `cas add .`, which the `add-project` recipe refuses.

`cas add` and `cas rename` call the recipes in [Mounting host projects](mounting-projects.md) and add the questions. `cas add` asks nothing when a mount already shows the path. `cas rename` prints the old and the new path on the host and in `/workspaces`, and for a repo in a group it lists the agents that lose their working directory.

## The container and its sessions

A command that needs the container asks before it starts a stopped one, because a start takes about 10 seconds.

`--stop`, `--restart`, `--recreate`, and the restart that applies an `add` or the `rename` of a mount, end the turn that an agent is in. Before that, `cas` lists the agent sessions that run in the container and asks. It asks nothing when no session runs. The transcripts are in the named volumes, so each session stays resumable with `cas resume`.

Claude sessions are listed with their resume command, and `cas` copies these commands to the clipboard after you confirm. Codex, Pi and Oh My Pi sessions are listed by project and agent, without a session id.

In Herdr, the tab of an agent keeps a `cas resume ...` command in a label, and a reopened tab runs it. See [Resume an agent session in a reopened Herdr tab](agent-resume.md).

## Test

[`scripts/test/cas-resume.sh`](../../scripts/test/cas-resume.sh) checks the resume commands that `cas` gives `exec.sh` for each agent form. It uses stubs of `just`, `docker` and `fzf`, so it starts no agent and needs no container.
