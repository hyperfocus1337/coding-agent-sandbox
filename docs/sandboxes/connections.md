# Connections

This page describes how the sandbox reaches other systems, and how the Mac reaches the sandbox: the SSH keys, the Docker in the sandbox, the ports, and Herdr.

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

The recipe gives `hc` the script [`herdr.sh`](../../scripts/sbx/run/herdr.sh) as its `--via` command, and the name `sbx`, because `hc` cannot make a name from a `--via` command. Herdr runs the `--via` command again each time the connection ends, and `sbx exec` starts a stopped sandbox. So with `sbx exec` as the command, a sandbox ran again 2 seconds after each stop. The script runs `sbx exec` only for a sandbox that runs.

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

The Herdr app of a phone does not show the machine `sbx`. See [workaround.md](workaround.md).
