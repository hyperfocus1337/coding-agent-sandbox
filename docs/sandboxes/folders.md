# Folders and agent state

The sandbox sees two kinds of folders of the Mac: the project folders of the mount list, and the shared folders of the kit, which keep the agent state. This page describes both, and the backup of the shared folders.

## Folders

The sandbox mounts the folders of the group and project mounts of its mount list, `sbx/mounts.yml`. See [cbx.md](../guides/cbx.md#mounts). Each folder has the same path in the sandbox as on the Mac, which is the default of `sbx`.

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

The sandbox has no mount for the SSH keys, the sudo password and the files of `config/`, which the devcontainer mounts. See [SSH keys](connections.md#ssh-keys) and [Fill the folders](#fill-the-folders).

With one sandbox, each agent can read and write each mounted folder, as in the devcontainer. A sandbox for each project isolates the projects from each other, but each sandbox takes 8 GiB of memory and 10 CPUs by default. The recipes do not make such sandboxes.

## Agent state

The kit in `sbx/kits/agent-state` keeps the logins, settings and history of the agents, as the named volumes of compose do for the devcontainer. A kit is a YAML file that adds settings to a sandbox. `just sbx create` adds the kit when it creates the sandbox, with this command:

```bash
sbx create --pull missing --template ghcr.io/hyperfocus1337/coding-agent-sandbox/template@<digest> --kit <repo>/sbx/kits/agent-state --name coding-agent-sandbox -e MISE_TRUSTED_CONFIG_PATHS=<folder>:<folder> -e NODE_OPTIONS=--max-old-space-size=4096 -e PI_OAUTH_CALLBACK_HOST=0.0.0.0 shell <folder> <folder> <other folder>
```

`NODE_OPTIONS` and `PI_OAUTH_CALLBACK_HOST` have the values that the devcontainer has. For the second one, see [Ports](connections.md#ports).

`sbx` applies a kit only when it creates the sandbox. An existing sandbox does not get the kit, and it does not get a path that you add to the kit later.

Each path of the kit is a host mount: a folder on the Mac that all sandboxes with the kit share, also at the same time. The folders stay after `sbx rm`, and the next sandbox with the kit gets them again. `sbx inspect <name>` shows the folder of each path, below `~/Library/Application Support/com.docker.sandboxes/sandboxes/kit-host-mounts`.

| Group               | Paths below `/home/agent`                                                                                                                                          |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Agents              | `.claude`, `.codex`, `.gemini`, `.pi`, `.omp`, `.freehand`, `.opencode`, `.local/share/opencode`, `.config/opencode`, `.agents`, `.gitlab`, `.config/ccstatusline` |
| Command-line logins | `.config/glab-cli`, `.config/gh`, `.config/neon`, `.config/cloudflare`, `.config/.wrangler`, `.config/context7`, `.aws`, `.azure`, `.oci`                          |
| Tools               | `.config/dcg`, `.config/vale`, `.config/direnv`, `.config/chezmoi`, `.config/herdr-app`, `.config/watch`, `.config/astro`                                          |
| Herdr               | `.config/herdr-core`, `.local/state/herdr-core`. See [Herdr](connections.md#herdr).                                                                                |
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

The seed runs `scripts/sbx/setup/host/paths.py` on each folder that it copied. For each group and project mount of the mount list, the script changes the `/workspaces` path to the folder on the Mac. It changes only the copy, not the devcontainer.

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

- `sbx` sets `safe.directory` and `core.checkStat` with `git config --global` at the create. A new sandbox has no `~/.gitconfig` then, so git writes them to `~/.config/git/config`, a file that chezmoi of coding-agent-config manages, and chezmoi then asks before each apply. So `just sbx create` runs [`git-config.sh`](../../scripts/sbx/setup/sandbox/git-config.sh) in the new sandbox. It moves these lines to `~/.gitconfig`, on the disk of the sandbox, and adds the include of the git identity there. In a check on 2026-12-13, `~/.gitconfig` stayed as it was through a stop and a start.
- `sbx` sets `GH_TOKEN` to a placeholder, and its proxy puts in the token of the secret store (`sbx secret ls`). A `gh auth login` in the sandbox has no effect, because the variable wins.

### The agent config in a new sandbox

`~/.config/chezmoi` keeps the state of chezmoi: for each file, what chezmoi wrote last. The disk of the sandbox is not shared, so a new sandbox has the state but not the files that chezmoi wrote to the disk, such as `~/.config/fish/conf.d`. chezmoi then asks before it writes each of these files again.

So `just sbx create` runs [`agent-config.sh`](../../scripts/sbx/setup/sandbox/agent-config.sh) in the new sandbox. It applies the chezmoi source of coding-agent-config, the repository next to this one, in two steps:

1. With `--force`, which does not ask: only the files that are gone, and the folders whose mode changed. Neither has content to lose.
2. Without `--force`: all the rest, with the scripts of the chezmoi source, as `just chezmoi` of coding-agent-config does.

In the second step chezmoi cannot ask. So it reports a file that changed since chezmoi wrote it, leaves the file as it is, and goes on. The create then prints a warning with the command that asks about each such file.

The script applies nothing in these cases:

- chezmoi has no state, as before the first seed. The seed fills only an empty folder, so `just sbx install-extensions` applies the config after the seed.
- The sandbox does not mount coding-agent-config.
- `just sbx seed` creates the sandbox. An apply before the seed would fill the folders, and the seed fills only an empty folder.

### Read the sessions on the Mac

`sbx` keeps each shared folder in a folder on the Mac with a hash as its name. A tool on the Mac that lists agent sessions looks for them below a home folder, such as `~/.claude/projects`. So `just sbx home` makes `~/.local/state/coding-agent-sandbox/home`, with a link for each shared folder at its path below the home of the sandbox, and prints that folder. `just sbx create` runs it for a new sandbox.

A tool reads the sessions of the sandbox with that folder as its `HOME`, also while the sandbox is stopped. A session names the folders of the Mac, so its paths need no change. The command that resumes such a session is `cbx resume <agent> <id> <folder>`. Run `just sbx home` again after a change of the kit.

### Backup

`just sbx backup` writes a snapshot of the shared folders of the kit with restic, as `just backup` does for the volumes of the devcontainer. The script is [`scripts/sbx/maintenance/backup.sh`](../../scripts/sbx/maintenance/backup.sh), and restic runs in a container of the Docker on the Mac. The project folders are not in the backup.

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

The sandbox must stay stopped during the restore. A machine of Herdr that reaches the sandbox with `sbx exec` starts it again 2 seconds after the stop, and `herdr-core` then writes its state folder, `.local/state/herdr-core`, while the restore writes it too. Add the machine with `just sbx herdr-add`, which does not start a stopped sandbox. See [Herdr](connections.md#herdr).

### Move the repository

`sbx` names each shared folder with a hash of two paths: the path of `sbx/kits/agent-state` in this repository, and the path in the sandbox. So after a move or a rename of the repository, or of a folder above it, each new sandbox gets new, empty folders. The old folders stay on the Mac, and no sandbox uses them. `cbx rename` refuses such a rename for this reason, and because `cbx` reads the repository at a fixed path.

A snapshot names each folder by its path in the sandbox, not by the hash. So the backup moves the state to the new folders:

1. Stop the agents, and run `just sbx backup`.
2. Remove the sandbox with `just sbx rm`, and move the repository.
3. Change the path in `host/fish/functions/cbx.fish`, in its completions, and in the two links in `~/.config/fish`.
4. Create the sandbox with `just sbx create`, and run `just sbx restore all`.

This sequence follows from how the backup works. It was not tested with a real move.
