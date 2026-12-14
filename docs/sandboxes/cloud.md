# Cloud sandboxes

`sbx --cloud` runs a sandbox on the infrastructure of Docker. A cloud sandbox has no folder of the Mac: not the folders of [Folders](folders.md#folders), and not the shared folders of [Agent state](folders.md#agent-state). So it starts with the tools of its image, no repository and no agent login, and the SSH agent of the Mac does not reach it. Local and cloud sandboxes are separate lists: `sbx ls` does not show a cloud sandbox.

On 2026-12-14, with `sbx` 0.56.0, `cloud-push`, `cloud-fetch`, `cloud-ttl` and `cloud-rm` ran against a cloud sandbox with the stock `shell` agent. `cloud-image` pushed the template image on the same day, but `cloud-create` failed on the size limit of the cloud, see [Size limit of the image](#size-limit-of-the-image). A cloud sandbox with the tools of this repository needs a smaller image, which does not exist yet.

`to-local` and `to-cloud` ran on the same day with a stock `shell` sandbox: the move to the Mac took 106 seconds, and the move back, with a repository, about 3.5 minutes. `to-cloud` is not checked with the sandbox of this repository, which has the kit and the folders of the mount list. The logins of the secret store are not checked.

## Cloud setup

Do these steps one time. The logins go into the secret store of the cloud, which is not a file in the sandbox, and only for the agents that you name here:

```bash
sbx --cloud secret set anthropic --oauth
sbx --cloud secret set openai --oauth
just sbx cloud-image
```

Without `--oauth`, `sbx` asks for an API key. `just sbx cloud-image` pushes the local template image to the registry name in `SBX_CLOUD_IMAGE` (`.env`), such as `docker.io/acme/coding-agent-sandbox:latest`. `cloud-create` starts each sandbox from that image with `sbx --cloud create --image-ref`, with 4 CPUs and 8 GiB of memory. The cloud pulls a private repository of Docker Hub with the Docker account of `sbx login`, so it needs no secret for the registry.

Create the repository as private before the first push. A push to a repository that does not exist creates it with the default visibility of the account, which can be public.

### Size limit of the image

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

## Create or move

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

`sbx move` asks its question in a terminal only, so `to-local` stops with an error in a script. `to-cloud` asks nothing for a sandbox that has no folder of the Mac. A move leaves a template behind. For `to-cloud`, it is a cloud template that backs the new sandbox: `sbx move` prints its id, and `sbx --cloud template rm <id>` removes it after the sandbox. For `to-local`, it is an image in the local store, which `sbx template ls` shows.

To start an agent in the repository of a cloud sandbox, name the folder:

```bash
sbx --cloud exec -it -w /home/agent/workspace/example task claude
```

## Repositories in the cloud

[`scripts/sbx/cloud.sh`](../../scripts/sbx/cloud.sh) takes a repository to the cloud as a git bundle, one file with the branches, the tags, `HEAD` and their commits, and clones it at `/home/agent/workspace/<repository>`. `sbx --cloud cp` drops the permissions and the symbolic links, so a copy of the folder shows each script as changed. These stay on the Mac: changes that are not in a commit, ignored files such as `.env`, and each other ref, such as a stash. The script warns about such changes.

The clone gets the `user.name` and `user.email` of the repository on the Mac, because the cloud sandbox has no git identity. Git LFS files arrive as pointers, not as the files: the cloud has no login for the LFS server. The script warns about them. `cloud-create` and `to-cloud` make the bundle first, so a repository without a commit stops them before a sandbox starts or moves.

`cloud-fetch` brings the branches of the clone back as `cloud-<name>/<branch>`, and its `HEAD` as `cloud-<name>/HEAD`, so the commits on a detached `HEAD` come back too. It changes no branch and no file on the Mac. The cloud sandbox has no login for GitHub or GitLab, so this is the way back for the commits of an agent:

```bash
just sbx cloud-fetch task ~/Repositories/acme/example
git -C ~/Repositories/acme/example merge cloud-task/main
```

## Lifetime and cost

A cloud sandbox costs money while it runs, by its size. It runs for 1 hour by default. `SBX_CLOUD_TTL` (`.env`) sets another time for `cloud-create` and `to-cloud`, such as `2h`, and `just sbx cloud-ttl task +2h` extends the time to at most 24 hours after the create. At the end of the time, the server stops the sandbox when it can start it again later, and deletes it otherwise. So run `cloud-fetch` before the time ends.
