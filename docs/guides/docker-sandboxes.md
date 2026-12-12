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

`just sbx build` builds `Dockerfile.sbx` on the local `devcontainer-agent:latest` image and loads the result into `sbx`. Run `just pull` or `just build` first to get a current agent image. Then start Claude Code in a sandbox on a project:

```bash
just sbx run claude ~/Repositories/acme/example
```

The recipe does these steps:

1. It loads your SSH keys into the SSH agent of the Mac. See [SSH keys](#ssh-keys).
2. When a sandbox of this agent on this project exists, it starts that sandbox again.
3. If not, it creates a sandbox from the template, with the kit of [Agent state](#agent-state).

`sbx` mounts the project at its host path, and the agent starts there. A stopped sandbox keeps its state. `sbx rm <name>` deletes the sandbox and keeps the project files on the host.

### Recipes

The recipes are in `sbx/mod.just`, and `just sbx` lists them. The other commands, such as `sbx ls`, `sbx stop` and `sbx rm`, have no recipe.

| Recipe                                       | Does                                                                             |
| -------------------------------------------- | -------------------------------------------------------------------------------- |
| `just sbx run <agent> [project] [arguments]` | Starts an agent in a sandbox. Without a project, it uses the current folder.     |
| `just sbx keys`                              | Loads the keys of `SBX_SSH_KEYS` into the SSH agent of the Mac. `run` does this. |
| `just sbx shell <name>`                      | Opens a fish shell in a sandbox.                                                 |
| `just sbx ssh-dir`                           | Prints the folder on the Mac that the sandboxes mount at `~/.ssh`.               |
| `just sbx build`                             | Builds the template and loads it into `sbx`.                                     |

### More folders

A sandbox can mount more than one folder. The first path is the project. Add each other folder as one more argument:

```bash
just sbx run claude ~/Repositories/acme/example ~/Repositories/acme/docs:ro ~/Repositories/acme/data:/workspace/data
```

| Argument         | Mount in the sandbox            |
| ---------------- | ------------------------------- |
| `PATH`           | At the host path, writable      |
| `PATH:ro`        | At the host path, read-only     |
| `PATH:TARGET`    | At the path `TARGET`, writable  |
| `PATH:TARGET:ro` | At the path `TARGET`, read-only |

`TARGET` is an absolute path in the sandbox, and each folder needs its own. The project does not accept a `TARGET`. Without a path argument, the sandbox mounts no host folder and the agent works in the filesystem of the sandbox.

## Agent state

The kit in `sbx/kits/agent-state` keeps the logins, settings and history of the agents, as the named volumes of compose do for the devcontainer. A kit is a YAML file that adds settings to a sandbox. `just sbx run` adds the kit when it creates a sandbox, with this command:

```bash
sbx run --pull never --template coding-agent-sandbox/devcontainer-sbx:local --kit <repo>/sbx/kits/agent-state claude ~/Repositories/acme/example
```

`sbx` applies a kit only when it creates the sandbox. An existing sandbox does not get the kit.

Each path of the kit is a host mount: a folder on the Mac that all sandboxes with the kit share, also at the same time. The folders stay after `sbx rm`, and the next sandbox with the kit gets them again. `sbx inspect <name>` shows the folder of each path, below `~/Library/Application Support/com.docker.sandboxes/sandboxes/kit-host-mounts`.

| Group               | Paths below `/home/agent`                                                                                                                             |
| ------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| Agents              | `.claude`, `.codex`, `.gemini`, `.pi`, `.omp`, `.opencode`, `.local/share/opencode`, `.config/opencode`, `.agents`, `.gitlab`, `.config/ccstatusline` |
| Command-line logins | `.config/glab-cli`, `.aws`, `.azure`, `.oci`                                                                                                          |
| SSH                 | `.ssh`                                                                                                                                                |
| Shell               | `.local/share/fish`, `backups`                                                                                                                        |

The kit also sets `CLAUDE_CONFIG_DIR` to `/home/agent/.claude`, as compose does. Claude Code then keeps `.claude.json` in the mount and does not show its first-run setup in each new sandbox.

The host mounts differ from the named volumes of compose:

- A host mount starts empty and hides the files that the image has at its path. A named volume copies those files on its first use. So the kit does not mount all of `~/.config`, where the image has `pnpm/config.yaml`. The logins of other tools in `~/.config`, such as `gh`, do not stay after `sbx rm`. In `~/.ssh`, the kit writes `known_hosts` again.
- The login files are on the Mac as plain files that your macOS user can read. With compose they are in the Docker VM.
- `sbx` finds the folders by the absolute path of the kit folder and the path in the sandbox. `just sbx run` uses the kit folder of the main checkout, also from a git worktree of this repo. After a move of the repo, a sandbox starts with empty folders.

## SSH keys

The `agent-state` kit forwards the SSH agent of the Mac into each sandbox that you create with it. The private keys stay on the Mac. A process in the sandbox can list the public keys and ask the agent for a login or a signature, and it cannot read a private key. In the sandbox, `SSH_AUTH_SOCK` is `/run/ssh-agent.sock`.

### Setup

Do these steps one time:

1. Name the keys that the agents can use in `.env`, as `SBX_SSH_KEYS`. Use file names in `~/.ssh` or absolute paths, with a space between them.
2. Create a sandbox with `just sbx run`.
3. Copy your SSH client config and your public keys to the folder that the sandboxes mount at `~/.ssh`.
4. Make sure that the sandbox sees the keys.

```bash
echo 'SBX_SSH_KEYS="your-key other-key"' >> .env
just sbx run claude ~/Repositories/acme/example
cp config/.ssh/config ~/.ssh/your-key.pub "$(just sbx ssh-dir)"
sbx exec -it <name> ssh-add -l
```

`just sbx run` loads the keys of `SBX_SSH_KEYS` into the SSH agent of the Mac before each start, because that agent has no keys after a restart of the Mac. For a key with a passphrase, `ssh-add` asks one time and keeps the passphrase in the macOS keychain. Without `SBX_SSH_KEYS`, the recipe loads no key, and it prints a warning when the agent is empty. `sbx` uses the `SSH_AUTH_SOCK` of the shell that creates, starts or joins the sandbox.

### Files in `~/.ssh`

All sandboxes with the kit share one `~/.ssh` folder, and it stays after `sbx rm`.

| File           | Source                                                                                                         |
| -------------- | -------------------------------------------------------------------------------------------------------------- |
| `known_hosts`  | The kit writes the host keys of `github.com` into a new folder. `ssh` adds each other host on the first login. |
| `config`       | You copy it. The `config/.ssh/config` of the devcontainer works without a change.                              |
| `your-key.pub` | You copy it, for each `IdentityFile` in `config`.                                                              |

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
| Each later `sbx create` with that agent | 18 s                                                                                       |
| Sandbox resources                       | 10 CPUs and 8 GiB of memory, by default                                                    |

Repeat the load after each new agent image. The old image stays in the `sbx` image store, also as a `sandbox-kit-assembled` tag after a sandbox used it, and `sbx template prune` without `--all` does not remove tagged images. To get the disk space back, list the unused images, then remove the old ones by name:

```bash
sbx template prune --all --dry-run
sbx template rm <image>
```

## Limits

| Topic                 | Behavior                                                                                                                                                                                                                                                                                 |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Docker in the sandbox | No Docker daemon. The template is not based on a `-docker` image of `sbx`, and the `docker:dind` sidecar of compose is not there.                                                                                                                                                        |
| Agent login and state | Without the kit of [Agent state](#agent-state), the agent settings and history start empty in each new sandbox. An agent with a credential in the `sbx` secret store (`sbx secret ls`) needs no login, because the proxy adds the credential. Log in to the other agents in the sandbox. |
| Compose features      | Published ports, herdr-core, Watchtower and the `entrypoint.sh` steps do not apply.                                                                                                                                                                                                      |
