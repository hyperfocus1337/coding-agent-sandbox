# Docker Sandboxes

[Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (the `sbx` CLI) runs an agent in a microVM. This repository runs its `devcontainer-agent` image as an `sbx` template. The devcontainer of the coding-agent-container repository runs the same image with docker compose, and it does not use the template.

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

The agent is a command in the sandbox. `claude`, `codex`, `pi` and `omp` get the flag that skips their approval prompts. Each other command runs as it is: `freehand`, which has no approval prompts, and commands such as `gemini` or `fish`. The arguments after the folder go to the agent, for example `just sbx run claude . --continue`. Without a folder, the agent starts in the current folder.

The sandbox runs until `sbx stop coding-agent-sandbox`, also with no session in it, because the kit asks for that. A stopped sandbox keeps its state. `sbx rm coding-agent-sandbox` deletes the sandbox and keeps the files on the host.

### Sessions

`just sbx run` starts each session through [`scripts/agents/exec.sh`](../../scripts/agents/exec.sh), the script that starts the agents of the devcontainer. So a session in the sandbox has these functions:

| Function              | Behavior                                                                                                                                                                                    |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Closed terminal       | `sbx exec` leaves the program running after a hangup. `exec.sh` stops each process of the session in the sandbox.                                                                           |
| Sleep of the Mac      | While the agent works, `caffeinate` holds off idle sleep. See [agent-sleep.md](agent-sleep.md).                                                                                             |
| Notifications         | The agent gets the `TERM_PROGRAM` of the host terminal, and Pi starts with its notify extension. See [agent-notifications.md](agent-notifications.md).                                      |
| Resume label in Herdr | `exec.sh` keeps the commands of `AGENT_RESUME` and `AGENT_RESUME_ID` on the terminal. [`cbx`](cbx.md#herdr) sets them, and `just sbx run` does not. See [agent-resume.md](agent-resume.md). |

### Another sandbox

`SBX_NAME` names the sandbox that `create`, `seed` and `run` use. Without it, the name is `coding-agent-sandbox`. Set it for one command, or in `.env` for each command in this repository:

```bash
SBX_NAME=example just sbx run claude ~/Repositories/acme/example
```

The first run creates the sandbox `example` with the same template, kit and folders. `build` and `keys` use no sandbox name: all sandboxes have the one template and the one SSH agent of the Mac.

Each sandbox with the kit has the same shared folders, so the sandbox `example` has the logins, settings and history of the first sandbox, and `just sbx seed` keeps the folders that have files. The sandboxes do not isolate the agent state or the mounted folders from each other. Each sandbox takes 8 GiB of memory and 10 CPUs by default, so stop the sandbox that you do not use with `sbx stop <name>`.

### Recipes

The recipes are in `sbx/mod.just`, with the larger ones as scripts in `scripts/sbx/`, and `just sbx` lists them. The fish function [`cbx`](cbx.md) is a front end to them, with the command forms of `cas`: it picks a project by its name, and it asks before it stops agent sessions.

| Recipe                                                           | Does                                                                                                            |
| ---------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `just sbx run <agent> [folder] [arguments]`                      | Starts an agent in the sandbox, in a folder that the sandbox mounts.                                            |
| `just sbx create`                                                | Creates the sandbox, when it does not exist. `run` and `seed` do this.                                          |
| `just sbx seed`                                                  | Fills the shared folders of the kit from the devcontainer and from `config/`.                                   |
| `just sbx keys`                                                  | Loads the keys of `SBX_SSH_KEYS` into the SSH agent of the Mac. `run` does this.                                |
| `just sbx ssh-dir`                                               | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.                                              |
| `just sbx build`                                                 | Builds the template and loads it into `sbx`.                                                                    |
| `just sbx start`, `stop`, `rm`, `status`                         | Start, stop or remove the sandbox, or print its state. `stop` and `rm` do not ask.                              |
| `just sbx projects [view]`                                       | List the projects, or the mounts with their state (`--table`, `--group`).                                       |
| `just sbx resolve-project <name>`, `mount-path <name>`           | Print the folder of a project, or its path below `/workspaces` of the devcontainer.                             |
| `just sbx transcript <pattern>`                                  | Copy a session transcript to `/tmp/copied-sessions` on the other side, the Mac or the sandbox.                  |
| `just sbx sessions <command>`, `agents`                          | List the Claude sessions with the command that resumes each, or all agent sessions.                             |
| `just sbx top [view]`                                            | Watch the agents, the sessions (`--sessions`), htop (`--htop`), the processes (`--ps`) or `vmstat` (`--stats`). |
| `just sbx backup`, `backups`, `restore <folder>`, `backup-check` | Back up or restore the shared folders of the kit. See [Backup](#backup).                                        |
| `just sbx update-agents`, `bump`, `update`, `install-extensions` | Update the agents or the `mise.toml` pins, or install the extensions. See [Updates](#updates).                  |
| `just sbx access-overview`                                       | Writes the access of glab, gh, aws, az, oci and SSH in the sandbox to `docs/host/access-overview-sbx.md`.       |
| `just sbx disk-usage`, `prune`                                   | Show the disk use of `sbx`, of the sandbox and of its Docker, or clean that Docker.                             |
| `just sbx cloud-create`, `to-cloud`, `to-local`, `cloud-fetch`   | Create a cloud sandbox, move the sandbox there, or fetch its work. See [Cloud sandboxes](#cloud-sandboxes).     |

A view of `just sbx top` ends in the sandbox when its terminal closes. `sbx exec` leaves a program running after a hangup, so [`scripts/sbx/top.sh`](../../scripts/sbx/top.sh) marks the program of each view and stops it then.

### Updates

These recipes run a recipe of the Justfile in the sandbox, as the devcontainer runs it. The sandbox has `DEVCONTAINER=true` from the image, so such a recipe does its work there. The progress lines of the updates show `[sandbox]`. See [version-management.md](version-management.md).

| Recipe                        | Does                                                                                          |
| ----------------------------- | --------------------------------------------------------------------------------------------- |
| `just sbx update-agents`      | Updates Pi, Oh My Pi, Codex and Claude Code on the Mac, then in the sandbox.                  |
| `just sbx bump [arguments]`   | Runs `just bump` in the sandbox, which writes the new pins to `mise.toml` of this repository. |
| `just sbx update`             | Runs `just bump` and then `just update-agents` in the sandbox. It does not update the Mac.    |
| `just sbx install-extensions` | Runs `just extensions` of the coding-agent-config repository in the sandbox.                  |

The updated programs are on the disk of the sandbox, so `sbx rm` and `cbx --recreate` remove them. A new sandbox has the versions of the template. The extensions are in the shared folders of the kit, so they stay.

### The agent of the sandbox

`sbx` has its own `claude` agent, and the recipes do not use it. The kit of that agent writes `~/.claude/settings.json` again at each create, with hooks of a program that this template does not have. It also mounts an empty folder at `~/.claude/skills`. `sbx` has no agent for Pi or Oh My Pi. So the sandbox has the `shell` agent, which changes no agent files, and `sbx exec` starts each agent.

### The marks of the sandbox

A path in the sandbox is the path on the Mac, so the folder does not show where a shell or an agent runs. These marks show it:

| Where                                           | Mark                                                                          | Written by                                             |
| ----------------------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------------ |
| The shell prompt                                | The prompt character is `sbx ❯`, in yellow, or in red after a failed command. | The kit, in `~/.config/starship.toml`, at each create. |
| The status line of Claude Code (`ccstatusline`) | `sbx` in black on yellow, at the start of the first line.                     | chezmoi of coding-agent-config, in a sandbox.          |
| The footer of Pi (`pi-footer`)                  | `sbx` in black on yellow, at the start of the first line.                     | chezmoi of coding-agent-config, in a sandbox.          |

The rest of the prompt is the default of Starship. The two status line configs are chezmoi templates of coding-agent-config, which add the mark where `SANDBOX_VM_ID` is set. So `just sbx install-extensions`, which applies chezmoi in the sandbox, writes the marks, and the configs of the devcontainer and of the Mac do not get them. Codex and Oh My Pi have no mark.

## Folders

The sandbox mounts the folders of the group and project mounts of its mount list, `sbx/mounts.yml`. See [cbx.md](cbx.md#mounts). Each folder has the same path in the sandbox as on the Mac, which is the default of `sbx`.

| Folder on the Mac               | Path in the devcontainer      | Path in the sandbox    |
| ------------------------------- | ----------------------------- | ---------------------- |
| `~/Repositories/<org>`, a group | `/workspaces/groups/<org>`    | `~/Repositories/<org>` |
| A project folder                | `/workspaces/projects/<name>` | The path on the Mac    |

An agent finds the sessions and the settings of a project by its path. With the paths of the Mac, a session of the sandbox and a session of an agent on the Mac name the same project path. A path that an agent prints is also valid on the Mac. The state that comes from the devcontainer names the `/workspaces` paths, so `just sbx seed` changes them in its copy. See [Paths in the copy](#paths-in-the-copy).

The first folder that `sbx` gets is the main workspace of the sandbox. The recipes give it the mount that holds this repository, or this repository when no mount holds it.

`sbx` accepts folders only when it creates a sandbox. To add a folder, add it to the mount list, then delete the sandbox. The next run creates the sandbox again:

```bash
just add-project ~/Repositories/acme
sbx rm coding-agent-sandbox
just sbx run claude ~/Repositories/acme/example
```

A new repository in a mounted group needs no new sandbox. The agent state stays after `sbx rm`, because it is in the shared folders of the kit.

### Other folders

`just sbx create` also mounts these folders, as the compose override does for the devcontainer:

| Folder on the Mac                          | Path in the sandbox            | Purpose                                                                      |
| ------------------------------------------ | ------------------------------ | ---------------------------------------------------------------------------- |
| `$TMPDIR`, read-only                       | The path on the Mac            | The terminal saves a pasted image here and pastes its path.                  |
| The clipboard folder of Raycast, read-only | The path on the Mac            | The terminal pastes the path of an image from the Raycast history.           |
| `~/.local/state/agent-changes`             | `~/.local/state/agent-changes` | The `track-session-changes` hook writes the files that each session changed. |

The change logs of a sandbox session go into the folder of the host sessions, not into `containers/<name>`. Their paths are paths on the Mac, so a reader on the Mac needs no path change. A session in the sandbox can read and change the logs of the host sessions.

The sandbox has no mount for the SSH keys, the sudo password and the files of `config/`, which the devcontainer mounts. See [SSH keys](#ssh-keys) and [Fill the folders](#fill-the-folders).

With one sandbox, each agent can read and write each mounted folder, as in the devcontainer. A sandbox for each project isolates the projects from each other, but each sandbox takes 8 GiB of memory and 10 CPUs by default. The recipes do not make such sandboxes.

## Agent state

The kit in `sbx/kits/agent-state` keeps the logins, settings and history of the agents, as the named volumes of compose do for the devcontainer. A kit is a YAML file that adds settings to a sandbox. `just sbx create` adds the kit when it creates the sandbox, with this command:

```bash
sbx create --pull never --template coding-agent-sandbox/devcontainer-sbx:local --kit <repo>/sbx/kits/agent-state --name coding-agent-sandbox -e MISE_TRUSTED_CONFIG_PATHS=<folder>:<folder> -e NODE_OPTIONS=--max-old-space-size=4096 -e PI_OAUTH_CALLBACK_HOST=0.0.0.0 shell <folder> <folder> <other folder>
```

`NODE_OPTIONS` and `PI_OAUTH_CALLBACK_HOST` have the values that the devcontainer has. For the second one, see [Ports](#ports).

`sbx` applies a kit only when it creates the sandbox. An existing sandbox does not get the kit, and it does not get a path that you add to the kit later.

Each path of the kit is a host mount: a folder on the Mac that all sandboxes with the kit share, also at the same time. The folders stay after `sbx rm`, and the next sandbox with the kit gets them again. `sbx inspect <name>` shows the folder of each path, below `~/Library/Application Support/com.docker.sandboxes/sandboxes/kit-host-mounts`.

| Group               | Paths below `/home/agent`                                                                                                                                          |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Agents              | `.claude`, `.codex`, `.gemini`, `.pi`, `.omp`, `.freehand`, `.opencode`, `.local/share/opencode`, `.config/opencode`, `.agents`, `.gitlab`, `.config/ccstatusline` |
| Command-line logins | `.config/glab-cli`, `.config/gh`, `.config/neon`, `.config/cloudflare`, `.config/.wrangler`, `.config/context7`, `.aws`, `.azure`, `.oci`                          |
| Tools               | `.config/dcg`, `.config/vale`, `.config/direnv`, `.config/chezmoi`, `.config/herdr-app`, `.config/watch`, `.config/astro`                                          |
| Herdr               | `.config/herdr-core`, `.local/state/herdr-core`. See [Herdr](#herdr).                                                                                              |
| Git                 | `.config/git`                                                                                                                                                      |
| SSH                 | `.ssh`                                                                                                                                                             |
| Shell               | `.local/share/fish`, `backups`                                                                                                                                     |

The kit also sets `CLAUDE_CONFIG_DIR` to `/home/agent/.claude`, as compose does. Claude Code then keeps `.claude.json` in the mount and does not show its first-run setup in each new sandbox. Without the kit entry `long-running@1`, `sbx` stops a sandbox a short time after its last session disconnects, and a program in the background stops with it.

The host mounts differ from the named volumes of compose:

- A host mount starts empty and hides the files that the image has at its path. A named volume copies those files on its first use. So the kit does not mount all of `~/.config`, where the image has `pnpm/config.yaml`. In `~/.ssh`, the kit writes `known_hosts` again.
- The kit mounts one folder in `~/.config` for each tool of the table. A tool that is not in the table loses its files there at `sbx rm`.
- The login files are on the Mac as plain files that your macOS user can read. With compose they are in the Docker VM.
- `sbx` finds the folders by the absolute path of the kit folder and the path in the sandbox. `just sbx create` uses the kit folder of the main checkout, also from a git worktree of this repo. After a move of the repo, a sandbox starts with empty folders, see [Move the repository](#move-the-repository).

### Fill the folders

The folders start empty. `just sbx seed` fills them from the devcontainer and from `config/`, so the sandbox needs no new logins. It creates the sandbox when it does not exist.

| Data         | Source                                                                                                   | Target                                                                      | On a second run                      |
| ------------ | -------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- | ------------------------------------ |
| Agent state  | Each path of the kit in the devcontainer, but not `~/.ssh` and the two folders of herdr-core             | The folder of that path, with the paths of the Mac                          | Only an empty folder gets the files. |
| Git identity | `config/.gitconfig`                                                                                      | `~/.config/git/gitconfig`, which the `~/.gitconfig` of the sandbox includes | Written again.                       |
| SSH files    | `config/.ssh/config`, the public key of each key in `SBX_SSH_KEYS`, and the folder of each `ControlPath` | `~/.ssh`                                                                    | Written again.                       |
| GitHub token | `gh auth token` in the devcontainer, which must run                                                      | The `sbx` secret store, for all sandboxes                                   | Written again.                       |
| herdr-core   | `config/herdr-core/config.toml`                                                                          | `~/.config/herdr-core`                                                      | Written again.                       |
| direnv       | The seed script, with the folders of the sandbox                                                         | `~/.config/direnv/direnv.toml`                                              | Written again.                       |

A folder with files stays as it is, so a second run does not put old files over the work of the sandbox. To copy a folder again, empty it first. Run the seed while no agent works in the devcontainer, because a file that changes during the copy can be incomplete. The seed does not copy `~/.ssh`, because the devcontainer has private keys there. It does not copy the folders of herdr-core, because a Herdr on the Mac refuses two machines with the identity of one core.

`oci` signs its requests with a private key, and it cannot use the SSH agent of the Mac. When `key_file` of `~/.oci/config` names a file in `~/.ssh`, copy that key to the shared folder at `~/.oci`, and set `key_file` to the new path.

direnv approves each `.envrc` below the folders of the sandbox, as it does below `/workspaces` in the devcontainer. An `.envrc` that loads a `.env` file thus puts those values into the shells of the sandbox.

After the seed, each setup has its own copy of the state, and a session of one setup does not show in the other. Both copies hold the same login tokens. When an agent renews its token in one setup, the other setup can lose that login. Log in again there.

### Paths in the copy

The seed runs `scripts/sbx/paths.py` on each folder that it copied. For each group and project mount of the mount list, the script changes the `/workspaces` path to the folder on the Mac. It changes only the copy, not the devcontainer.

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
- A path of an older layout, such as `/workspaces/<repo>`, and a mount that is not in the mount list.

A changed file keeps its modification time, because the agents sort the sessions on it. A second run changes nothing. A session from the sandbox does not show in the devcontainer, because it names a path that the devcontainer does not have.

Two paths of the table follow from what `sbx` does in a sandbox:

- `sbx` sets `safe.directory` and `core.checkStat` with `git config --global` at the create. A new sandbox has no `~/.gitconfig` then, so git writes them to `~/.config/git/config`, a file that chezmoi of coding-agent-config manages, and chezmoi then asks before each apply. So `just sbx create` runs [`git-config.sh`](../../scripts/sbx/git-config.sh) in the new sandbox. It moves these lines to `~/.gitconfig`, on the disk of the sandbox, and adds the include of the git identity there. In a check on 2026-12-13, `~/.gitconfig` stayed as it was through a stop and a start.
- `sbx` sets `GH_TOKEN` to a placeholder, and its proxy puts in the token of the secret store (`sbx secret ls`). A `gh auth login` in the sandbox has no effect, because the variable wins.

### Read the sessions on the Mac

`sbx` keeps each shared folder in a folder on the Mac with a hash as its name. A tool on the Mac that lists agent sessions looks for them below a home folder, such as `~/.claude/projects`. So `just sbx home` makes `~/.local/state/coding-agent-sandbox/home`, with a link for each shared folder at its path below the home of the sandbox, and prints that folder. `just sbx create` runs it for a new sandbox.

A tool reads the sessions of the sandbox with that folder as its `HOME`, also while the sandbox is stopped. A session names the folders of the Mac, so its paths need no change. The command that resumes such a session is `cbx resume <agent> <id> <folder>`. Run `just sbx home` again after a change of the kit.

### Backup

`just sbx backup` writes a snapshot of the shared folders of the kit with restic, as `just backup` does for the volumes of the devcontainer. The script is [`scripts/sbx/backup.sh`](../../scripts/sbx/backup.sh), and restic runs in a container of the Docker on the Mac. The project folders are not in the backup.

| Topic      | Behavior                                                                                                                                   |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Repository | `~/Backups/coding-agent-sandbox-sbx`, or `SANDBOX_BACKUP_REPO`. It is not the repository of the devcontainer.                              |
| Password   | `config/.restic-password`, the file of the devcontainer backup. Without it nobody can read the backups, so keep a copy on another machine. |
| Folders    | Each path of the kit that the sandbox mounts. The sandbox must exist, because `sbx inspect` gives the folders.                             |
| Names      | A folder has the name of its path below `/home/agent`, with `-` for each `/`: `.claude`, `.config-gh`.                                     |
| Retention  | 7 daily, 4 weekly and 6 monthly snapshots.                                                                                                 |

`just sbx restore <folder>` makes a folder equal to its copy in the newest snapshot, and deletes the files that the snapshot does not have. Give the path below the home of the sandbox, or `all`, and optionally a snapshot id of `just sbx backups`:

```bash
just sbx restore .claude
just sbx restore .config/gh 1a2b3c4d
```

All sandboxes with the kit share the folders, and a restore under a running agent breaks its session. So for a sandbox that runs, the recipe lists the agent sessions, asks, and stops the sandbox. After the restore it starts the sandbox again. Stop each other sandbox with the kit yourself before a restore. A backup runs while the sandbox is up: a file that an agent writes at that moment, such as a SQLite database, can be stored half-written.

The sandbox must stay stopped during the restore. A machine of Herdr that reaches the sandbox with `sbx exec` starts it again 2 seconds after the stop, and `herdr-core` then writes its state folder, `.local/state/herdr-core`, while the restore writes it too. Add the machine with `just sbx herdr-add`, which does not start a stopped sandbox. See [Herdr](#herdr).

### Move the repository

`sbx` names each shared folder with a hash of two paths: the path of `sbx/kits/agent-state` in this repository, and the path in the sandbox. So after a move or a rename of the repository, or of a folder above it, each new sandbox gets new, empty folders. The old folders stay on the Mac, and no sandbox uses them. `cbx rename` refuses such a rename for this reason, and because `cbx` reads the repository at a fixed path.

A snapshot names each folder by its path in the sandbox, not by the hash. So the backup moves the state to the new folders:

1. Stop the agents, and run `just sbx backup`.
2. Remove the sandbox with `just sbx rm`, and move the repository.
3. Change the path in `host/fish/functions/cbx.fish`, in its completions, and in the two links in `~/.config/fish`.
4. Create the sandbox with `just sbx create`, and run `just sbx restore all`.

This sequence follows from how the backup works. It was not tested with a real move.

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

| File           | Source                                                                                                                                                    |
| -------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `known_hosts`  | The kit writes the host keys of `github.com` into a new folder. `ssh` adds each other host on the first login.                                            |
| `config`       | `just sbx seed` copies `config/.ssh/config`, the file of the devcontainer.                                                                                |
| `your-key.pub` | `just sbx seed` copies it, for each key in `SBX_SSH_KEYS`.                                                                                                |
| `sockets`      | `just sbx seed` makes the folder of each `ControlPath ~/.ssh/…` line in `config`. `ssh` does not make it, and each login to such a host fails without it. |

An `IdentityFile ~/.ssh/your-key` line works without the private key when `your-key.pub` is in the same folder: `ssh` reads the public key and asks the agent for the signature. Without a `config`, `ssh` tries each key of the agent in turn. On a host where you have more than one account, that can select the wrong account, so give such a host an `IdentityFile` and `IdentitiesOnly yes`.

### Which keys a sandbox can use

The kit sets no limit on hosts. A sandbox can use each key in the agent, for a login to each host that the network policy permits and for signatures such as signed commits. `SBX_SSH_KEYS` limits what the recipe loads, but a sandbox also sees each key that you load with `ssh-add` yourself. To keep your other keys out, put the keys for the agents in a second SSH agent and give its socket to `sbx`:

```bash
sbx settings set ssh.agentSocketPath <socket>
sbx daemon restart
```

A sandbox without the kit gets the SSH agent only when its own kit asks for it. The stock `shell` kit does not.

## Docker

The template has Docker Engine, and `sbx` starts it in each sandbox. The devcontainer of the coding-agent-container repository has a `docker:dind` sidecar in its place.

| Topic           | Behavior                                                                                                                                                                           |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Engine          | `sbx` starts `dockerd` for an image with the label `com.docker.sandboxes.start-docker`, before the startup commands of the kit. `agent` is in the group `docker`.                  |
| Privilege       | With the label, the sandbox is a privileged container in its microVM. The microVM stays the isolation boundary.                                                                    |
| Data            | Images, containers and volumes are on a disk of 10 GB at `/var/lib/docker`. `sbx rm` deletes it. `sbx settings set sandbox.disk.dockerVolume 20g` sets the size for new sandboxes. |
| Bind mounts     | The engine is in the sandbox, so `docker run -v "$PWD:/src"` shows the files of a mounted folder.                                                                                  |
| Published ports | A port of an inner container opens on `localhost` of the sandbox. For the Mac, publish it also with `sbx port publish`, see [Ports](#ports).                                       |

The label is the mechanism of `sbx` 0.56.0, which refuses the kit capability `dockerd@1` as unsupported. When `sbx` supports that capability, it takes the place of the label.

## Ports

A sandbox has no published ports at its start. Publish a port when a program needs it, for example a development server on port 3000:

```bash
sbx port publish coding-agent-sandbox 3000:3000
```

The port opens on `127.0.0.1` of the Mac. A published port does not reach a program that listens only on `127.0.0.1` in the sandbox: the connection is reset. The program must listen on `0.0.0.0`. So `just sbx create` sets `PI_OAUTH_CALLBACK_HOST=0.0.0.0` for the OAuth callback of Pi, as compose does.

Freehand has no such variable. Its ChatGPT sign-in returns to a port on `127.0.0.1`, so in the sandbox log in with an API key: `freehand login anthropic` or `freehand login openai`. For the ChatGPT sign-in, the Freehand container guide logs in on the host, into the folder that the container mounts. Here that folder is the link of `just sbx home`, and this method is not checked in the sandbox:

```sh
FREEHAND_HOME="$(just sbx home)/.freehand" freehand login
```

## Herdr

The image has herdr-core (`hc`), so a Herdr on the Mac can add the sandbox as a machine. Add the machine with the recipe:

```sh
just sbx herdr-add
```

The recipe gives `hc` the script [`herdr.sh`](../../scripts/sbx/herdr.sh) as its `--via` command, and the name `sbx`, because `hc` cannot make a name from a `--via` command. Herdr runs the `--via` command again each time the connection ends, and `sbx exec` starts a stopped sandbox. So with `sbx exec` as the command, a sandbox ran again 2 seconds after each stop. The script runs `sbx exec` only for a sandbox that runs.

In a check on 2026-12-13 with the script, a stopped sandbox stayed stopped for 75 seconds, and Herdr showed the machine as `unreachable`. After `just sbx start`, the machine was `connected` again in 4 seconds. To change a machine that was added with `sbx exec`, run `hc machine rm sbx`, then the recipe.

A terminal on the machine `sbx` had the same `PATH`, `CLAUDE_CONFIG_DIR` and `MISE_CONFIG_DIR` as a terminal of the devcontainer. [`hc-awake.sh`](../../scripts/agents/hc-awake.sh) watches one machine, by default `sandbox`. For the agents that `hc` starts in the sandbox, run `scripts/agents/hc-awake.sh sbx`.

The kit and the seed give the sandbox what compose gives the devcontainer:

| Part                         | In the devcontainer                                         | In the sandbox                                                                                         |
| ---------------------------- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| Settings                     | A mount of `config/herdr-core`                              | `just sbx seed` copies `config/herdr-core/config.toml` to the shared folder at `~/.config/herdr-core`. |
| Identity of the core         | A named volume                                              | The shared folder at `~/.local/state/herdr-core`. It starts empty, so the sandbox is a new machine.    |
| `/etc/machine-id`            | A mount of `config/machine-id`                              | The kit writes a fixed id when `sbx` creates the sandbox. It is not the id of the devcontainer.        |
| Environment of the terminals | `entrypoint.sh` writes `/etc/profile.d/10-container-env.sh` | The kit runs `entrypoint.sh` at each start of the sandbox, which writes the same file.                 |

All sandboxes with the kit share the identity folder and the machine id. Add only one of them as a machine.

## Cloud sandboxes

`sbx --cloud` runs a sandbox on the infrastructure of Docker. A cloud sandbox has no folder of the Mac: not the folders of [Folders](#folders), and not the shared folders of [Agent state](#agent-state). So it starts with the tools of its image, no repository and no agent login, and the SSH agent of the Mac does not reach it. Local and cloud sandboxes are separate lists: `sbx ls` does not show a cloud sandbox.

On 2026-12-14, with `sbx` 0.56.0, `cloud-push`, `cloud-fetch`, `cloud-ttl` and `cloud-rm` ran against a cloud sandbox with the stock `shell` agent. `cloud-image` pushed the template image on the same day, but `cloud-create` failed on the size limit of the cloud, see [Size limit of the image](#size-limit-of-the-image). A cloud sandbox with the tools of this repository needs a smaller image, which does not exist yet. `to-cloud`, `to-local` and the logins of the secret store are not yet checked.

### Cloud setup

Do these steps one time. The logins go into the secret store of the cloud, which is not a file in the sandbox, and only for the agents that you name here:

```bash
sbx --cloud secret set anthropic --oauth
sbx --cloud secret set openai --oauth
just sbx cloud-image
```

Without `--oauth`, `sbx` asks for an API key. `just sbx cloud-image` pushes the local template image to the registry name in `SBX_CLOUD_IMAGE` (`.env`), such as `docker.io/acme/coding-agent-sandbox:latest`. `cloud-create` starts each sandbox from that image with `sbx --cloud create --image-ref`, with 4 CPUs and 8 GiB of memory. The cloud pulls a private repository of Docker Hub with the Docker account of `sbx login`, so it needs no secret for the registry.

Create the repository as private before the first push. A push to a repository that does not exist creates it with the default visibility of the account, which can be public.

#### Size limit of the image

The cloud takes an image of at most 3.00 GiB compressed, and the template image is 5.58 GiB. So on 2026-12-14 `cloud-image` pushed the image in 17 minutes, and `cloud-create` then failed with `image exceeds maximum allowed size`. The table gives the compressed size up to each image of the chain, for the arm64 build of that day:

| Image up to            | Compressed size |
| ---------------------- | --------------- |
| `devcontainer-base`    | 0.27 GiB        |
| `devcontainer-node`    | 1.44 GiB        |
| `devcontainer-tooling` | 3.83 GiB        |
| `devcontainer-python`  | 5.12 GiB        |
| `devcontainer-agent`   | 5.52 GiB        |
| The `sbx` template     | 5.58 GiB        |

An image below the limit works: on the same day `--image-ref` created a sandbox from the public image `docker.io/docker/sandbox-templates:shell` in 12 seconds, and from a copy of that image in a private Docker Hub repository in 23 seconds.

`sbx --cloud template load` is the other way to the cloud: it uploads a tar of the image from the Mac. It failed for the template image on 2026-12-14. The registry push stopped with a 401 after 5 minutes, and the stream that `sbx` changed to ended after 1 hour 34 minutes and about 5 GB with `cloud service request failed: unknown`.

### Create or move

| Recipe                                                 | Does                                                                                                  |
| ------------------------------------------------------ | ----------------------------------------------------------------------------------------------------- |
| `just sbx cloud-create <name> [folder]`                | Creates a cloud sandbox from the image, then takes the repository of the folder to it.                |
| `just sbx to-cloud [folder]`                           | Moves the disk of the sandbox to a cloud sandbox with the same name, then takes the repository to it. |
| `just sbx to-local <name>`                             | Moves the disk of a cloud sandbox to a new local sandbox, `moved-<name>`.                             |
| `just sbx cloud-push <name> <folder>`                  | Takes the repository of the folder to a cloud sandbox.                                                |
| `just sbx cloud-fetch <name> <folder>`                 | Fetches the branches of the cloud sandbox into the repository on the Mac.                             |
| `just sbx cloud-ls`, `cloud-attach <name>`             | List the cloud sandboxes, or open a terminal in one.                                                  |
| `just sbx cloud-ttl <name> [+time]`, `cloud-rm <name>` | Show or extend the time that a sandbox has left, or remove the sandbox.                               |

`to-cloud` moves the sandbox of `SBX_NAME`. `sbx move` asks first, because the folders of the Mac do not travel, and then stops the local sandbox with the agent sessions in it. The local sandbox stays: `just sbx start` starts it again. A sandbox that `to-local` makes has no kit and no folders of the mount list. `sbx --cloud rm` asks before it deletes, and the recipe keeps that question.

To start an agent in the repository of a cloud sandbox, name the folder:

```bash
sbx --cloud exec -it -w /home/agent/workspace/example task claude
```

### Repositories in the cloud

[`scripts/sbx/cloud.sh`](../../scripts/sbx/cloud.sh) takes a repository to the cloud as a git bundle, one file with the branches, the tags, `HEAD` and their commits, and clones it at `/home/agent/workspace/<repository>`. `sbx --cloud cp` drops the permissions and the symbolic links, so a copy of the folder shows each script as changed. These stay on the Mac: changes that are not in a commit, ignored files such as `.env`, and each other ref, such as a stash. The script warns about such changes.

The clone gets the `user.name` and `user.email` of the repository on the Mac, because the cloud sandbox has no git identity. Git LFS files arrive as pointers, not as the files: the cloud has no login for the LFS server. The script warns about them. `cloud-create` and `to-cloud` make the bundle first, so a repository without a commit stops them before a sandbox starts or moves.

`cloud-fetch` brings the branches of the clone back as `cloud-<name>/<branch>`, and its `HEAD` as `cloud-<name>/HEAD`, so the commits on a detached `HEAD` come back too. It changes no branch and no file on the Mac. The cloud sandbox has no login for GitHub or GitLab, so this is the way back for the commits of an agent:

```bash
just sbx cloud-fetch task ~/Repositories/acme/example
git -C ~/Repositories/acme/example merge cloud-task/main
```

### Lifetime and cost

A cloud sandbox costs money while it runs, by its size. It runs for 1 hour by default. `SBX_CLOUD_TTL` (`.env`) sets another time for `cloud-create` and `to-cloud`, such as `2h`, and `just sbx cloud-ttl task +2h` extends the time to at most 24 hours after the create. At the end of the time, the server stops the sandbox when it can start it again later, and deletes it otherwise. So run `cloud-fetch` before the time ends.

## What the adapter changes

`sbx` needs a user `agent` with UID 1000, a real `/home/agent` directory, passwordless sudo, and the proxy variables kept across sudo. The agent image has the user and the home, so `Dockerfile.sbx` adds these parts:

- It gives `agent` passwordless sudo. The devcontainer asks for a password in its place. In `sbx`, the microVM is the isolation boundary.
- It keeps the proxy variables across sudo, because root commands such as `sudo apt-get install` go through the sandbox proxy.
- It installs Docker Engine in a layer of 206 MB, puts `agent` in the group `docker`, and sets the label that starts the engine. See [Docker](#docker).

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

On 2026-12-13, with Docker Engine in the template, the build took 38 s and the load took 4 min 11 s.

Repeat the load after each new agent image. The old image stays in the `sbx` image store, also as a `sandbox-kit-assembled` tag after a sandbox used it, and `sbx template prune` without `--all` does not remove tagged images. To get the disk space back, list the unused images, then remove the old ones by name:

```bash
sbx template prune --all --dry-run
sbx template rm <image>
```

## Limits

| Topic                 | Behavior                                                                                                                               |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| Agent login and state | The shared folders of [Agent state](#agent-state) start empty. Fill them with `just sbx seed`, or log in to each agent in the sandbox. |
| Folders               | The sandbox gets its folders when `sbx` creates it. A new mount in the mount list needs a new sandbox. See [Folders](#folders).        |
| Devcontainer recipes  | The recipes of the coding-agent-container repository use `docker`. They do not see the sandbox: use `just sbx <recipe>` here.          |
| Compose features      | Watchtower and the sudo password of `entrypoint.sh` do not apply. A new agent image needs `just sbx build` and a new sandbox.          |
| Memory                | A sandbox that runs keeps its memory, 8 GiB by default, until `sbx stop`.                                                              |
