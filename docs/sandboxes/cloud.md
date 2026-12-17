# Cloud sandboxes

`sbx --cloud` runs a sandbox on the infrastructure of Docker. A cloud sandbox has no folder of the Mac: not the folders of [Folders](folders.md#folders), and not the shared folders of [Agent state](folders.md#agent-state). So it starts with the tools of its image, no repository and no agent login, and the SSH agent of the Mac does not reach it. Local and cloud sandboxes are separate lists: `sbx ls` does not show a cloud sandbox.

On 2026-12-14, with `sbx` 0.56.0, `cloud push`, `cloud fetch`, `cloud ttl` and `cloud rm` ran against a cloud sandbox with the stock `shell` agent. `cloud image` pushed the template image on the same day, but `cloud create` failed on the size limit of the cloud, see [Size limit of the image](#size-limit-of-the-image). Since 2026-12-16, `cloud image` builds a smaller cloud template, without the large tools of the extras layer: 2.81 GiB on 2026-12-17. See [Size limit of the image](#size-limit-of-the-image). A cloud sandbox from that template is not checked yet.

`cloud return` and `cloud move` ran on the same day with a stock `shell` sandbox: the move to the Mac took 106 seconds, and the move back, with a repository, about 3.5 minutes. `cloud move` is not checked with the sandbox of this repository, which has the kit and the folders of the mount list. The logins of the secret store are not checked.

## Cloud setup

Do these steps one time. The logins go into the secret store of the cloud, which is not a file in the sandbox, and only for the agents that you name here:

```bash
sbx --cloud secret set anthropic --oauth
sbx --cloud secret set openai --oauth
just sbx cloud image
```

Without `--oauth`, `sbx` asks for an API key. `just sbx cloud image` builds the cloud template and pushes it to the registry name in `SBX_CLOUD_IMAGE` (`.env`), such as `docker.io/acme/coding-agent-sandbox:latest`. The cloud template is `Dockerfile.agent` and `Dockerfile.sbx` on the `devcontainer-python` image, without the extras layer. `cloud create` starts each sandbox from that image with `sbx --cloud create --image-ref`, with 4 CPUs and 8 GiB of memory. The cloud pulls a private repository of Docker Hub with the Docker account of `sbx login`, so it needs no secret for the registry.

Create the repository as private before the first push. A push to a repository that does not exist creates it with the default visibility of the account, which can be public.

### Size limit of the image

The cloud takes an image of at most 3.00 GiB compressed, and the template image is 5.58 GiB. So on 2026-12-14 `cloud image` pushed the image in 17 minutes, and `cloud create` then failed with `image exceeds maximum allowed size`. The table gives the compressed size up to each image of the chain, for the arm64 build of that day:

| Image up to            | Compressed size |
| ---------------------- | --------------- |
| `devcontainer-base`    | 0.27 GiB        |
| `devcontainer-node`    | 1.44 GiB        |
| `devcontainer-tooling` | 3.83 GiB        |
| `devcontainer-python`  | 5.12 GiB        |
| `devcontainer-agent`   | 5.52 GiB        |
| The `sbx` template     | 5.58 GiB        |

On 2026-12-16 two changes made the images smaller:

- Each step that installs as `agent` mounts a build cache on `~/.cache`. Before, the download caches of mise, uv and pnpm were 3.5 GB of the image. This made the full agent image 1.03 GiB smaller, and it has the same tools.
- [`Dockerfile.extras`](../../Dockerfile.extras) holds the large tools that a cloud sandbox does not need: the Playwright browser stack, Ansible (without ansible-lint, which the lint-code hook of coding-agent-config needs), Emacs, ffmpeg, yt-dlp and the Azure, AWS and Oracle Cloud CLIs. `devcontainer-agent` builds on it. The cloud template skips it and keeps the apt Chromium of the tooling layer for `chrome-devtools-mcp` and the Mermaid CLI.

The table gives the compressed sizes of the arm64 build of that day. They are the sums of the compressed layers after a `docker push` to a registry on the Mac:

| Image                                        | Compressed size |
| -------------------------------------------- | --------------- |
| `devcontainer-python`                        | 2.80 GiB        |
| `devcontainer-agent`, with the extras layer  | 4.29 GiB        |
| The cloud template, without the extras layer | 2.82 GiB        |

An image below the limit works: on the same day `--image-ref` created a sandbox from the public image `docker.io/docker/sandbox-templates:shell` in 12 seconds, and from a copy of that image in a private Docker Hub repository in 23 seconds.

On 2026-12-17 a rebuild with no change to the repository made the cloud template 3.13 GiB. The `pnpm add -g` packages had no version pin: `codex-acp` grew from below 32 MiB to 165 MiB, and `opencode-ai` from 77 MiB to 155 MiB. These changes brought the template back to 2.81 GiB, with `ansible-lint` in it:

- Each `pnpm add -g` package has an `ARG` pin, so the size changes only with a bump.
- The ACP adapters (`codex-acp`, `claude-agent-acp`, `pi-acp`) moved to `Dockerfile.extras`. agent-shell on the Mac starts them with `docker exec`, and nothing does that in a cloud sandbox.
- `just sbx cloud image` pushes the template as the `size-check` tag first and adds up its compressed layers. Above 2.9 GiB it stops, and the tag of `SBX_CLOUD_IMAGE` stays as it was.

`sbx --cloud template load` is the other way to the cloud: it uploads a tar of the image from the Mac. It failed for the template image on 2026-12-14. The registry push stopped with a 401 after 5 minutes, and the stream that `sbx` changed to ended after 1 hour 34 minutes and about 5 GB with `cloud service request failed: unknown`.

### Kits and the size limit

On 2026-12-16, with `sbx` 0.56.0, a test checked if kits get around the limit: two mixins of 1.66 GiB of random data each, which are below the limit one at a time and above it together. The test did not get to the size check of the cloud, but it showed how a cloud sandbox gets its kits:

- `sbx --cloud create shell --kit <folder> --kit <folder>` builds each kit on the Mac, then puts the two kits and the `shell` kit into one image (`3 kits — assembling into one image`) and uploads it as one cloud template. So the cloud gets the sum of the kits, as with `cloud image`. A split of the image into kits makes a smaller image only when a sandbox uses fewer kits.
- The build of a kit needs a Buildx builder with the `docker-container` driver. With the `docker` driver of OrbStack, the build stops with `OCI exporter is not supported for the docker driver`. `BUILDX_BUILDER=<builder>` selects the builder for one command.
- The upload failed two times, after 68.6 and 44.5 minutes, at about 0.8 MB/s. The chunked push stopped at 256 MiB of the first blob of 1.66 GiB, the token request got `401 Unauthorized`, and the stream that `sbx` changed to ended with `upload kit image: cloud service request failed: bad gateway`. This is the failure of `template load`.
- `docker buildx build <folder> -f <folder>/<kit>.yaml -t <ref> --push` publishes a kit. The push of the two kits to Docker Hub took 32 minutes. `sbx` names a kit after its repository, so two kits from one repository stop the create with `duplicate kit name`. The descriptor has no field for the name.

## Create or move

| Recipe                                                 | Does                                                                                                  |
| ------------------------------------------------------ | ----------------------------------------------------------------------------------------------------- |
| `just sbx cloud create <name> [folder]`                | Creates a cloud sandbox from the image, then takes the repository of the folder to it.                |
| `just sbx cloud move [folder]`                         | Moves the disk of the sandbox to a cloud sandbox with the same name, then takes the repository to it. |
| `just sbx cloud return <name>`                         | Moves the disk of a cloud sandbox to a new local sandbox, `moved-<name>`.                             |
| `just sbx cloud push <name> <folder>`                  | Takes the repository of the folder to a cloud sandbox.                                                |
| `just sbx cloud fetch <name> <folder>`                 | Fetches the branches of the cloud sandbox into the repository on the Mac.                             |
| `just sbx cloud ls`, `cloud attach <name>`             | List the cloud sandboxes, or open a terminal in one.                                                  |
| `just sbx cloud ttl <name> [+time]`, `cloud rm <name>` | Show or extend the time that a sandbox has left, or remove the sandbox.                               |

`cloud move` moves the sandbox of `SBX_NAME`. `sbx move` asks first, because the folders of the Mac do not travel, and then stops the local sandbox with the agent sessions in it. The local sandbox stays: `just sbx start` starts it again. A sandbox that `cloud return` makes has no kit and no folders of the mount list. `sbx --cloud rm` asks before it deletes, and the recipe keeps that question.

`sbx move` asks its question in a terminal only, so `cloud return` stops with an error in a script. `cloud move` asks nothing for a sandbox that has no folder of the Mac. A move leaves a template behind. For `cloud move`, it is a cloud template that backs the new sandbox: `sbx move` prints its id, and `sbx --cloud template rm <id>` removes it after the sandbox. For `cloud return`, it is an image in the local store, which `sbx template ls` shows.

To start an agent in the repository of a cloud sandbox, name the folder:

```bash
sbx --cloud exec -it -w /home/agent/workspace/example task claude
```

## Repositories in the cloud

[`scripts/sbx/cloud/cloud.sh`](../../scripts/sbx/cloud/cloud.sh) takes a repository to the cloud as a git bundle, one file with the branches, the tags, `HEAD` and their commits, and clones it at `/home/agent/workspace/<repository>`. `sbx --cloud cp` drops the permissions and the symbolic links, so a copy of the folder shows each script as changed. These stay on the Mac: changes that are not in a commit, ignored files such as `.env`, and each other ref, such as a stash. The script warns about such changes.

The clone gets the `user.name` and `user.email` of the repository on the Mac, because the cloud sandbox has no git identity. Git LFS files arrive as pointers, not as the files: the cloud has no login for the LFS server. The script warns about them. `cloud create` and `cloud move` make the bundle first, so a repository without a commit stops them before a sandbox starts or moves.

`cloud fetch` brings the branches of the clone back as `cloud-<name>/<branch>`, and its `HEAD` as `cloud-<name>/HEAD`, so the commits on a detached `HEAD` come back too. It changes no branch and no file on the Mac. The cloud sandbox has no login for GitHub or GitLab, so this is the way back for the commits of an agent:

```bash
just sbx cloud fetch task ~/Repositories/acme/example
git -C ~/Repositories/acme/example merge cloud-task/main
```

## Lifetime and cost

A cloud sandbox costs money while it runs, by its size. It runs for 1 hour by default. `SBX_CLOUD_TTL` (`.env`) sets another time for `cloud create` and `cloud move`, such as `2h`, and `just sbx cloud ttl task +2h` extends the time to at most 24 hours after the create. At the end of the time, the server stops the sandbox when it can start it again later, and deletes it otherwise. So run `cloud fetch` before the time ends.
