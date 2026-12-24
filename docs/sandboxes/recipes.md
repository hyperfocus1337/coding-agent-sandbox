# Recipes

The recipes are in `sbx/mod.just`, with the larger ones as scripts in `scripts/sbx/`, and `just sbx` lists them. The fish function [`cbx`](../guides/cbx.md) is a front end to them, with the command forms of `cas`: it picks a project by its name, and it asks before it stops agent sessions.

| Recipe                                                               | Does                                                                                                            |
| -------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `just sbx run <agent> [folder] [arguments]`                          | Starts an agent in the sandbox, in a folder that the sandbox mounts.                                            |
| `just sbx create`                                                    | Creates the sandbox, when it does not exist. `run` and `seed` do this.                                          |
| `just sbx seed`                                                      | Fills the shared folders of the kit from the devcontainer and from `config/`.                                   |
| `just sbx keys`                                                      | Loads the keys of `SBX_SSH_KEYS` into the SSH agent of the Mac. `start`, `run` and `access-overview` do this.   |
| `just sbx ssh-dir`                                                   | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.                                              |
| `just sbx build`                                                     | Builds the template and loads it into `sbx`.                                                                    |
| `just sbx start`, `stop`, `rm`, `status`                             | Start, stop or remove the sandbox, or print its state. `stop` and `rm` do not ask.                              |
| `just sbx projects [view]`                                           | List the projects, or the mounts with their state (`--table`, `--group`).                                       |
| `just sbx resolve-project <name>`, `mount-path <name>`               | Print the folder of a project, or its path below `/workspaces` of the devcontainer.                             |
| `just sbx transcript <pattern>`                                      | Copy a session transcript to `/tmp/copied-sessions` on the other side, the Mac or the sandbox.                  |
| `just sbx sessions <command>`, `agents`                              | List the Claude sessions with the command that resumes each, or all agent sessions.                             |
| `just sbx scratch`                                                   | List the scratch files of the agents, which go with the sandbox: the size and the newest entries.               |
| `just sbx top [view]`                                                | Watch the agents, the sessions (`--sessions`), htop (`--htop`), the processes (`--ps`) or `vmstat` (`--stats`). |
| `just sbx backup`, `backups`, `restore <folder>`, `backup-check`     | Back up or restore the shared folders of the kit. See [Backup](folders.md#backup).                              |
| `just sbx update-agents`, `bump`, `update`, `install-extensions`     | Update the agents or the `mise.toml` pins, or install the extensions. See [Updates](#updates).                  |
| `just sbx access-overview`                                           | Writes the access of glab, gh, aws, az, oci and SSH in the sandbox to `docs/host/access-overview-sbx.md`.       |
| `just sbx disk-usage`, `prune`                                       | Show the disk use of `sbx`, of the sandbox and of its Docker, or clean that Docker.                             |
| `just sbx outdated`                                                  | Tells whether the registry has a newer template. See [The template of GHCR](template.md#the-template-of-ghcr).  |
| `just sbx pull-template`                                             | Gets the template of a registry into `sbx`, so that the next create needs no pull.                              |
| `just sbx cloud create`, `cloud move`, `cloud return`, `cloud fetch` | Create a cloud sandbox, move the sandbox there, or fetch its work. See [Cloud sandboxes](cloud.md).             |

A view of `just sbx top` ends in the sandbox when its terminal closes. `sbx exec` leaves a program running after a hangup, so [`scripts/sbx/run/top.sh`](../../scripts/sbx/run/top.sh) marks the program of each view and stops it then.

## Updates

These recipes run a recipe of the Justfile in the sandbox, as the devcontainer runs it. The sandbox has `DEVCONTAINER=true` from the image, so such a recipe does its work there. The progress lines of the updates show `[sandbox]`. See [version-management.md](../guides/version-management.md).

| Recipe                        | Does                                                                                          |
| ----------------------------- | --------------------------------------------------------------------------------------------- |
| `just sbx update-agents`      | Updates Pi, Oh My Pi, Codex and Claude Code on the Mac, then in the sandbox.                  |
| `just sbx bump [arguments]`   | Runs `just bump` in the sandbox, which writes the new pins to `mise.toml` of this repository. |
| `just sbx update`             | Runs `just bump` and then `just update-agents` in the sandbox. It does not update the Mac.    |
| `just sbx install-extensions` | Runs `just extensions` of the coding-agent-config repository in the sandbox.                  |

The updated programs are on the disk of the sandbox, so `sbx rm` and `cbx --recreate` remove them. A new sandbox has the versions of the template. The extensions are in the shared folders of the kit, so they stay.

## The agent of the sandbox

`sbx` has its own `claude` agent, and the recipes do not use it. The kit of that agent writes `~/.claude/settings.json` again at each create, with hooks of a program that this template does not have. It also mounts an empty folder at `~/.claude/skills`. `sbx` has no agent for Pi or Oh My Pi. So the sandbox has the `shell` agent, which changes no agent files, and `sbx exec` starts each agent.

## The marks of the sandbox

A path in the sandbox is the path on the Mac, so the folder does not show where a shell or an agent runs. These marks show it:

| Where                                           | Mark                                                                          | Written by                                             |
| ----------------------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------------ |
| The shell prompt                                | The prompt character is `sbx ❯`, in yellow, or in red after a failed command. | The kit, in `~/.config/starship.toml`, at each create. |
| The status line of Claude Code (`ccstatusline`) | `sbx` in black on yellow, at the start of the first line.                     | chezmoi of coding-agent-config, in a sandbox.          |
| The footer of Pi (`pi-footer`)                  | `sbx` in black on yellow, at the start of the first line.                     | chezmoi of coding-agent-config, in a sandbox.          |

The rest of the prompt is the default of Starship. The two status line configs are chezmoi templates of coding-agent-config, which add the mark where `SANDBOX_VM_ID` is set. So `just sbx install-extensions`, which applies chezmoi in the sandbox, writes the marks, and the configs of the devcontainer and of the Mac do not get them. Codex and Oh My Pi have no mark.
