# Docker Sandboxes experiment

[Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (the `sbx` CLI) runs an agent in a microVM. This repo can run its `devcontainer-agent` image as an `sbx` template, next to the compose devcontainer. This is an experiment: the compose setup does not change and does not use the template.

## Setup

Do these steps one time. `sbx` needs macOS 14 or later on Apple silicon, and a Docker account.

```bash
brew tap docker/tap
brew install docker/tap/sbx
sbx login
sbx policy init allow-all
```

The `allow-all` network policy is global: every local sandbox can reach every host. The sandbox proxy still sees all traffic. To change one rule, use `sbx policy allow`, `sbx policy deny` or `sbx policy rm`. `sbx policy reset --force` deletes all custom rules of all sandboxes and stops the running sandboxes. After a reset, run `sbx policy init` again.

## Build and run

`just sbx build` builds `Dockerfile.sbx` on the local `devcontainer-agent:latest` image and loads the result into `sbx`. Run `just pull` or `just build` first to get a current agent image. Then fill the shared folders of the agents one time, and start Claude Code in a folder:

```bash
just sbx seed
just sbx run claude ~/Repositories/acme/example
```

The recipes use one sandbox, `coding-agent-sandbox`, for all folders and all agents, as the devcontainer is one container. For a sandbox with another name, see [Another sandbox](#another-sandbox). `just sbx run` does these steps:

1. It loads your SSH keys into the SSH agent of the Mac. See [SSH keys](#ssh-keys).
2. When the sandbox does not exist, it creates the sandbox from the template, with the kit of [Agent state](#agent-state) and the folders of [Folders](#folders).
3. It starts the agent in the sandbox, in that folder. A stopped sandbox starts first.

The agent is a command in the sandbox. `claude`, `codex`, `pi` and `omp` get the flag that skips their approval prompts, and each other command, such as `gemini` or `fish`, runs as it is. The arguments after the folder go to the agent, for example `just sbx run claude . --continue`. Without a folder, the agent starts in the current folder.

`sbx stop coding-agent-sandbox` stops the sandbox, and it keeps its state. `sbx rm coding-agent-sandbox` deletes the sandbox and keeps the files on the host.

### Another sandbox

`SBX_NAME` names the sandbox that `create`, `seed` and `run` use. Without it, the name is `coding-agent-sandbox`. Set it for one command, or in `.env` for each command in this repository:

```bash
SBX_NAME=example just sbx run claude ~/Repositories/acme/example
```

The first run creates the sandbox `example` with the same template, kit and folders. `build` and `keys` use no sandbox name: all sandboxes have the one template and the one SSH agent of the Mac.

Each sandbox with the kit has the same shared folders, so the sandbox `example` has the logins, settings and history of the first sandbox, and `just sbx seed` keeps the folders that have files. The sandboxes do not isolate the agent state or the mounted folders from each other. Each sandbox takes 8 GiB of memory and 10 CPUs by default, so stop the sandbox that you do not use with `sbx stop <name>`.

### Recipes

The recipes are in `sbx/mod.just`, with the larger ones as scripts in `scripts/sbx/`, and `just sbx` lists them. The other commands, such as `sbx ls`, `sbx stop` and `sbx rm`, have no recipe.

| Recipe                                      | Does                                                                             |
| ------------------------------------------- | -------------------------------------------------------------------------------- |
| `just sbx run <agent> [folder] [arguments]` | Starts an agent in the sandbox, in a folder that the sandbox mounts.             |
| `just sbx create`                           | Creates the sandbox, when it does not exist. `run` and `seed` do this.           |
| `just sbx seed`                             | Fills the shared folders of the kit from the devcontainer and from `config/`.    |
| `just sbx keys`                             | Loads the keys of `SBX_SSH_KEYS` into the SSH agent of the Mac. `run` does this. |
| `just sbx ssh-dir`                          | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.               |
| `just sbx build`                            | Builds the template and loads it into `sbx`.                                     |

### The agent of the sandbox

`sbx` has its own `claude` agent, and the recipes do not use it. The kit of that agent writes `~/.claude/settings.json` again at each create, with hooks of a program that this template does not have. It also mounts an empty folder at `~/.claude/skills`. `sbx` has no agent for Pi or Oh My Pi. So the sandbox has the `shell` agent, which changes no agent files, and `sbx exec` starts each agent.

### The marks of the sandbox

A path in the sandbox is the path on the Mac, so the folder does not show where a shell or an agent runs. These marks show it:

| Where                                           | Mark                                                                          | Written by                                             |
| ----------------------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------------ |
| The shell prompt                                | The prompt character is `sbx ❯`, in yellow, or in red after a failed command. | The kit, in `~/.config/starship.toml`, at each create. |
| The status line of Claude Code (`ccstatusline`) | `sbx` in black on yellow, at the start of the first line.                     | `just sbx seed`, in the copy of the config.            |
| The footer of Pi (`pi-footer`)                  | `sbx` in black on yellow, at the start of the first line.                     | `just sbx seed`, in the copy of the config.            |

The rest of the prompt is the default of Starship. The sandbox has its own copy of the two status line configs, so the configs of the devcontainer and of the Mac do not change. Codex and Oh My Pi have no mark.

## Folders

The sandbox mounts the folders of the group and project mounts of `.devcontainer/docker-compose.override.yml`. See [mounting-projects.md](mounting-projects.md). Each folder has the same path in the sandbox as on the Mac, which is the default of `sbx`.

| Folder on the Mac               | Path in the devcontainer      | Path in the sandbox    |
| ------------------------------- | ----------------------------- | ---------------------- |
| `~/Repositories/<org>`, a group | `/workspaces/groups/<org>`    | `~/Repositories/<org>` |
| A project folder                | `/workspaces/projects/<name>` | The path on the Mac    |

An agent finds the sessions and the settings of a project by its path. With the paths of the Mac, a session of the sandbox and a session of an agent on the Mac name the same project path. A path that an agent prints is also valid on the Mac. The state that comes from the devcontainer names the `/workspaces` paths, so `just sbx seed` changes them in its copy. See [Paths in the copy](#paths-in-the-copy).

The first folder that `sbx` gets is the main workspace of the sandbox. The recipes give it the mount that holds this repository, or this repository when no mount holds it.

`sbx` accepts folders only when it creates a sandbox. To add a folder, add it to the override, then delete the sandbox. The next run creates the sandbox again:

```bash
just add-project ~/Repositories/acme
sbx rm coding-agent-sandbox
just sbx run claude ~/Repositories/acme/example
```

A new repository in a mounted group needs no new sandbox. The agent state stays after `sbx rm`, because it is in the shared folders of the kit. The other mounts of the override, such as the folder for pasted screenshots, are not in the sandbox.

With one sandbox, each agent can read and write each mounted folder, as in the devcontainer. A sandbox for each project isolates the projects from each other, but each sandbox takes 8 GiB of memory and 10 CPUs by default. The recipes do not make such sandboxes.

## Agent state

The kit in `sbx/kits/agent-state` keeps the logins, settings and history of the agents, as the named volumes of compose do for the devcontainer. A kit is a YAML file that adds settings to a sandbox. `just sbx create` adds the kit when it creates the sandbox, with this command:

```bash
sbx create --pull never --template coding-agent-sandbox/devcontainer-sbx:local --kit <repo>/sbx/kits/agent-state --name coding-agent-sandbox -e MISE_TRUSTED_CONFIG_PATHS=<folder>:<folder> shell <folder> <folder>
```

`sbx` applies a kit only when it creates the sandbox. An existing sandbox does not get the kit, and it does not get a path that you add to the kit later.

Each path of the kit is a host mount: a folder on the Mac that all sandboxes with the kit share, also at the same time. The folders stay after `sbx rm`, and the next sandbox with the kit gets them again. `sbx inspect <name>` shows the folder of each path, below `~/Library/Application Support/com.docker.sandboxes/sandboxes/kit-host-mounts`.

| Group               | Paths below `/home/agent`                                                                                                                             |
| ------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| Agents              | `.claude`, `.codex`, `.gemini`, `.pi`, `.omp`, `.opencode`, `.local/share/opencode`, `.config/opencode`, `.agents`, `.gitlab`, `.config/ccstatusline` |
| Command-line logins | `.config/glab-cli`, `.aws`, `.azure`, `.oci`                                                                                                          |
| Git                 | `.config/git`                                                                                                                                         |
| SSH                 | `.ssh`                                                                                                                                                |
| Shell               | `.local/share/fish`, `backups`                                                                                                                        |

The kit also sets `CLAUDE_CONFIG_DIR` to `/home/agent/.claude`, as compose does. Claude Code then keeps `.claude.json` in the mount and does not show its first-run setup in each new sandbox.

The host mounts differ from the named volumes of compose:

- A host mount starts empty and hides the files that the image has at its path. A named volume copies those files on its first use. So the kit does not mount all of `~/.config`, where the image has `pnpm/config.yaml`. The logins of other tools in `~/.config`, such as `wrangler`, do not stay after `sbx rm`. In `~/.ssh`, the kit writes `known_hosts` again.
- The login files are on the Mac as plain files that your macOS user can read. With compose they are in the Docker VM.
- `sbx` finds the folders by the absolute path of the kit folder and the path in the sandbox. `just sbx create` uses the kit folder of the main checkout, also from a git worktree of this repo. After a move of the repo, a sandbox starts with empty folders.

### Fill the folders

The folders start empty. `just sbx seed` fills them from the devcontainer and from `config/`, so the sandbox needs no new logins. It creates the sandbox when it does not exist.

| Data         | Source                                                                 | Target                                                                                                   | On a second run                      |
| ------------ | ---------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- | ------------------------------------ |
| Agent state  | Each path of the kit in the devcontainer, but not `~/.ssh`             | The folder of that path, with the paths of the Mac                                                       | Only an empty folder gets the files. |
| Git identity | `config/.gitconfig`                                                    | `~/.config/git/gitconfig`, which `~/.config/git/config` includes                                         | Written again.                       |
| SSH files    | `config/.ssh/config`, and the public key of each key in `SBX_SSH_KEYS` | `~/.ssh`                                                                                                 | Written again.                       |
| GitHub token | `gh auth token` in the devcontainer, which must run                    | The `sbx` secret store, for all sandboxes                                                                | Written again.                       |
| Sandbox mark | The seed script                                                        | The status line configs of Claude Code and Pi, see [The marks of the sandbox](#the-marks-of-the-sandbox) | Added when it is not there.          |

A folder with files stays as it is, so a second run does not put old files over the work of the sandbox. To copy a folder again, empty it first. Run the seed while no agent works in the devcontainer, because a file that changes during the copy can be incomplete. The seed does not copy `~/.ssh`, because the devcontainer has private keys there.

After the seed, each setup has its own copy of the state, and a session of one setup does not show in the other. Both copies hold the same login tokens. When an agent renews its token in one setup, the other setup can lose that login. Log in again there.

### Paths in the copy

The seed runs `scripts/sbx/paths.py` on each folder that it copied. For each group and project mount of the compose override, the script changes the `/workspaces` path to the folder on the Mac. It changes only the copy, not the devcontainer.

| Agent    | What changes                                                                                                                                             |
| -------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Claude   | The project folders in `projects/`, with the sessions and the memory. The project paths in `.claude.json`, `history.jsonl` and `installed_plugins.json`. |
| Codex    | The project paths in `config.toml`, and the `cwd` column of the session index in `state_<n>.sqlite`.                                                     |
| Pi       | The session folders in `agent/sessions/`.                                                                                                                |
| Oh My Pi | The session folders in `agent/sessions/`, and the `cwd` columns of `agent/history.db`.                                                                   |
| All four | In each transcript, the fields `cwd`, `original_cwd`, `workingDirectory`, `project` and `projectPath`.                                                   |

These parts keep the `/workspaces` paths:

- The text of the messages, the tool calls and their results. A message can hold a thinking block with a signature, and the model provider refuses a changed block. So a resumed session can name a file at its old path.
- The file backups of Claude. Do not rewind an old session to a point from before the seed.
- A path of an older layout, such as `/workspaces/<repo>`, and a mount that is not in the override.

A changed file keeps its modification time, because the agents sort the sessions on it. A second run changes nothing. A session from the sandbox does not show in the devcontainer, because it names a path that the devcontainer does not have.

Two paths of the table follow from what `sbx` does in a sandbox:

- `sbx` writes `~/.gitconfig`. So the git identity is in `~/.config/git`, the other folder where git reads its config.
- `sbx` sets `GH_TOKEN` to a placeholder, and its proxy puts in the token of the secret store (`sbx secret ls`). A `gh auth login` in the sandbox has no effect, because the variable wins.

## SSH keys

The `agent-state` kit forwards the SSH agent of the Mac into each sandbox that you create with it. The private keys stay on the Mac. A process in the sandbox can list the public keys and ask the agent for a login or a signature, and it cannot read a private key. In the sandbox, `SSH_AUTH_SOCK` is `/run/ssh-agent.sock`.

### Setup

Do these steps one time:

1. Name the keys that the agents can use in `.env`, as `SBX_SSH_KEYS`. Use file names in `~/.ssh` or absolute paths, with a space between them.
2. Run `just sbx seed`. It copies your SSH client config and the public key of each named key to the folder that the sandboxes mount at `~/.ssh`.
3. Make sure that the sandbox sees the keys.

```bash
echo 'SBX_SSH_KEYS="your-key other-key"' >> .env
just sbx keys
just sbx seed
sbx exec -it coding-agent-sandbox ssh-add -l
```

`just sbx run` loads the keys of `SBX_SSH_KEYS` into the SSH agent of the Mac before each start, because that agent has no keys after a restart of the Mac. For a key with a passphrase, `ssh-add` asks one time and keeps the passphrase in the macOS keychain. Without `SBX_SSH_KEYS`, the recipe loads no key, and it prints a warning when the agent is empty. `sbx` uses the `SSH_AUTH_SOCK` of the shell that creates, starts or joins the sandbox.

### Files in `~/.ssh`

All sandboxes with the kit share one `~/.ssh` folder, and it stays after `sbx rm`.

| File           | Source                                                                                                         |
| -------------- | -------------------------------------------------------------------------------------------------------------- |
| `known_hosts`  | The kit writes the host keys of `github.com` into a new folder. `ssh` adds each other host on the first login. |
| `config`       | `just sbx seed` copies `config/.ssh/config`, the file of the devcontainer.                                     |
| `your-key.pub` | `just sbx seed` copies it, for each key in `SBX_SSH_KEYS`.                                                     |

An `IdentityFile ~/.ssh/your-key` line works without the private key when `your-key.pub` is in the same folder: `ssh` reads the public key and asks the agent for the signature. Without a `config`, `ssh` tries each key of the agent in turn. On a host where you have more than one account, that can select the wrong account, so give such a host an `IdentityFile` and `IdentitiesOnly yes`.

### Which keys a sandbox can use

The kit sets no limit on hosts. A sandbox can use each key in the agent, for a login to each host that the network policy permits and for signatures such as signed commits. `SBX_SSH_KEYS` limits what the recipe loads, but a sandbox also sees each key that you load with `ssh-add` yourself. To keep your other keys out, put the keys for the agents in a second SSH agent and give its socket to `sbx`:

```bash
sbx settings set ssh.agentSocketPath <socket>
sbx daemon restart
```

A sandbox without the kit gets the SSH agent only when its own kit asks for it. The stock `shell` kit does not.

## What the adapter changes

`sbx` needs a user `agent` with UID 1000, a real `/home/agent` directory, passwordless sudo, and the proxy variables kept across sudo. The agent image has the user and the home, so `Dockerfile.sbx` adds one layer of 116 bytes with the sudo rule:

- It gives `agent` passwordless sudo. This removes the guard of [sudo-password.md](sudo-password.md). In `sbx`, the microVM is the isolation boundary.
- It keeps the proxy variables across sudo, because root commands such as `sudo apt-get install` go through the sandbox proxy.

The agent image links `/home/user` to `/home/agent`, for paths from before the user got the name `agent`. `sbx` accepts this link. It refuses to start only when `/home/agent` is the symlink.

## Measured cost

Measured on 2026-12-12 with `sbx` 0.56.0, on a Mac with 10 CPUs:

| Step                                    | Cost                                                                                       |
| --------------------------------------- | ------------------------------------------------------------------------------------------ |
| Build of `Dockerfile.sbx`               | 9 s, one layer of 116 bytes                                                                |
| `sbx template load` of the 17 GB image  | 4 min 32 s                                                                                 |
| Disk that `sbx` uses for the template   | 16 GB after the load and 30 GB after the first sandbox, in addition to the image in Docker |
| First `sbx create` from the template    | 4 min 43 s, with the `shell` agent                                                         |
| `just sbx create` with 23 folders       | 71 s                                                                                       |
| Each later `sbx create` with that agent | 18 s                                                                                       |
| Sandbox resources                       | 10 CPUs and 8 GiB of memory, by default                                                    |

Repeat the load after each new agent image. The old image stays in the `sbx` image store, also as a `sandbox-kit-assembled` tag after a sandbox used it, and `sbx template prune` without `--all` does not remove tagged images. To get the disk space back, list the unused images, then remove the old ones by name:

```bash
sbx template prune --all --dry-run
sbx template rm <image>
```

## Limits

| Topic                 | Behavior                                                                                                                                |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| Docker in the sandbox | No Docker daemon. The template is not based on a `-docker` image of `sbx`, and the `docker:dind` sidecar of compose is not there.       |
| Agent login and state | The shared folders of [Agent state](#agent-state) start empty. Fill them with `just sbx seed`, or log in to each agent in the sandbox.  |
| Folders               | The sandbox gets its folders when `sbx` creates it. A new mount in the compose override needs a new sandbox. See [Folders](#folders).   |
| Devcontainer recipes  | `just sessions`, `just agent-usage`, and the sleep guard and resume labels of `exec.sh` use `docker exec`. They do not see the sandbox. |
| Compose features      | Published ports, herdr-core, Watchtower and the `entrypoint.sh` steps do not apply.                                                     |
