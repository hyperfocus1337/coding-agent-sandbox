# Tool and language version management

Languages (Node, Python, Go) and the pinned release binaries (git-delta, git-lfs, glab, just, just-lsp, terraform, kubectl, helm, kustomize, k3s, yq, starship, shfmt, gitleaks, betterleaks, vale, typos, dcg, rclone, worktrunk, d2) plus the package managers (pnpm, yarn, uv) the JS developer CLIs from npm (typescript, prettier, eslint, oxlint, biome and others) and the Python CLIs from PyPI (ruff, pyright, pytest, ansible, markitdown, oci-cli and others) are all installed and pinned through [mise](https://github.com/jdx/mise). This replaces the old hand-rolled system (`versions.lock` + `scripts/versions/{manifest,install,resolve}.sh`) and the Corepack dance.

## How it works

mise is installed once in `Dockerfile.base` via Debian's `extrepo` (the vendor-recommended [Docker recipe](https://github.com/jdx/mise/blob/main/docs/mise-cookbook/docker.md)). Its data and config live outside `$HOME` so the baked-in tools survive the devcontainer's `$HOME` volume mounts:

```dockerfile
ENV MISE_DATA_DIR="/usr/local/share/mise"
ENV MISE_CONFIG_DIR="/usr/local/share/mise"
ENV PATH="/usr/local/share/mise/shims:$PATH"
```

Every version lives in one file: [`mise.toml`](../../mise.toml) at the repo root. `Dockerfile.base` COPYs it in as mise's global config (`/usr/local/share/mise/config.toml`), then each layer materializes only its subset with `mise install <tools>`, reading the pins from that config:

| Layer                | `mise install …`                                                                                                                                                                                |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Dockerfile.base`    | `yq`, `starship`                                                                                                                                                                                |
| `Dockerfile.node`    | `node`, `pnpm`, `yarn`, the `npm:` tools except `npm:@playwright/cli`                                                                                                                           |
| `Dockerfile.tooling` | `glab`, `just`, `terraform`, `kubectl`, `helm`, `kustomize`, `k3s`, `git-delta`, `git-lfs`, `just-lsp`, `shfmt`, `gitleaks`, `betterleaks`, `vale`, `typos`, `dcg`, `rclone`, `worktrunk`, `d2` |
| `Dockerfile.python`  | `python`, `uv`, the `pypi:` tools except `pypi:ansible-core` and `pypi:oci-cli`                                                                                                                 |
| `Dockerfile.extras`  | `go`, `conda:emacs`, `conda:ffmpeg`, `yt-dlp`, `pypi:ansible-core`, `pypi:oci-cli`, `npm:@playwright/cli`                                                                                       |

`mise install <tool>` installs the tool into `MISE_DATA_DIR` at the version pinned in `mise.toml` and writes a shim onto `PATH`. Because the shims dir is on `PATH`, the tools resolve in any shell without activation; `config.fish` additionally runs `mise activate fish` so a developer can `mise use` new tools at runtime.

Managing versions from one file outside the container is the point: edit `mise.toml`, rebuild, done. It beats build-args (which would spread `ARG` declarations across three Dockerfiles plus the Justfile and CI) because mise reads the file natively with no glue.

## Backends

Most tools resolve by short name through mise's built-in [registry](https://mise.jdx.dev/registry.html) (`mise registry` lists them). The others use an explicit backend:

- **git-delta** — `aqua:dandavison/delta@<ver>` (its registry short name is `delta`; the explicit aqua backend is unambiguous).
- **just-lsp** — `github:terror/just-lsp@<ver>`. It is not in the registry, so the `github` backend downloads and extracts the GitHub release binary directly, which is exactly what the retired `install.sh` did. Use `github:`, not `ubi:`: mise deprecated the `ubi` backend and removes it in mise 2027.1.0.
- **Emacs**: `conda:emacs@<ver>`. Emacs is not in the registry, and GNU publishes no Linux binaries. The `conda` backend installs the prebuilt conda-forge package for amd64 and arm64 with all its dependencies, about 1.2 GB. Debian had no Emacs 31 package on 2026-11-08, and a source build takes 1 to 3 hours on arm64 under QEMU in CI (commit 9f0a6ea has the measurements). `mise ls-remote conda:emacs` lists the versions.
- **JS developer CLIs**: `npm:<package>@<ver>`. mise installs each one in its own folder with its built-in installer (aube), which does not run the build scripts of dependencies and refuses a dependency that lost its trusted publisher. `allow_builds = ["<package>"]` approves a build script.
- **Python CLIs**: `pypi:<package>@<ver>`. mise installs each one with uv into its own environment, on the Python that `mise.toml` pins. The `extras` and `with` options add extras and more packages to that environment, as for `pypi:markitdown` and `pypi:ansible-core`.

## Common tasks

**Pin or change a version.** Edit the tool's line in `mise.toml` and rebuild. That file is the single source of truth (the role `versions.lock` used to play).

**See newer versions.** Run `just outdated`, which runs `mise outdated --bump --local`. It lists every pin in `mise.toml` that has a newer release, also across a major version.

**Bump to the newest versions.** Run `just bump` to rewrite those pins in `mise.toml`, or edit them by hand, then rebuild. `just bump` installs each new version where it runs, so from the host it runs itself in the running devcontainer. On the host, `update mise` runs it after the bump of the host pins and commits `mise.toml`. `just sbx bump` runs it in the sandbox of Docker Sandboxes.

**Add a new tool.** Add a `<tool> = "<version>"` line to `mise.toml`, then add the tool name to the `mise install …` call in the appropriate layer (base for prompt/data tools, node for Node runtimes, tooling for dev binaries, python for Python tooling, extras for large tools that a cloud sandbox does not need). If the short name is not in the registry, use an explicit backend as the key (`"aqua:owner/repo"`, `github:`, `gitlab:`, `npm:`, `pypi:`).

**Update agents.** Run `just update-agents` to update Pi and its extensions, OMP, Codex, Claude Code, and Claude's plugin marketplaces and user-scope plugins. From the host, it updates the host first, then the devcontainer. Inside the devcontainer, it updates only the devcontainer. `just sbx update-agents` updates the host and then the sandbox of Docker Sandboxes, see [recipes.md](../sandboxes/recipes.md#updates).

Each progress line identifies the platform and tool component, including individual Claude plugins and version checks. Terminal output uses cyan for `[host]`, magenta for `[devcontainer]` and for `[sandbox]`, yellow for `RUN`, green for `OK`, and red for `FAIL`. `OK` means the command succeeded; the component might already be up to date. Colors also work for the devcontainer run launched from the host. Redirected output, `TERM=dumb`, and a nonempty `NO_COLOR` disable colors.

Failed steps do not stop subsequent updates; the command exits nonzero if any step fails.

## What is deliberately not on mise

**git** is the notable one. Trixie's apt git is 2.47.3 and `worktree.useRelativePaths` needs 2.48+.

The mise `conda` backend has a newer one, but `conda:git` takes 280 MB and brings its own CA bundle, with which HTTPS to GitHub failed in the container. The other backends cannot install git: git publishes no release binaries (`git/git` has zero GitHub release assets, and aqua has no entry), so `aqua:`/`ubi:`/`github:` have nothing to download, and git is not a mise core tool.

The remaining mise route is a plugin that compiles from source, which means running third-party bash or vendoring a plugin of our own. Neither is worth it for one tool, so `Dockerfile.tooling` builds git from the official kernel.org tarball in a single block, with `GIT_VERSION` and two sha256 hashes pinned as `ARG`s there.

Debian sid's 2.55.0 package was rejected: it depends on `libcurl4-gnutls`, which `Breaks` trixie's `libcurl3t64-gnutls` and would remove `libproxy1v5`, `glib-networking` and the gstreamer plugins with it. The 2.53.0 package in `trixie-backports` installs, but lacks the security fixes of 2.53.1. For the condition to switch to it, see [base-image-git-version.md](../research/base-image-git-version.md#update-of-2026-12-24).

Base OS utilities stay on apt, the agent CLIs stay on `pnpm add -g`, because `just update-agents` updates them to the latest release in the running container. `@mermaid-js/mermaid-cli` also stays on pnpm: mise refuses its dependency `chromium-bidi@157.0.8090-0`, which has no trusted publisher. semgrep stays a uv tool: it starts itself again as `osemgrep` through the first `semgrep` on `PATH`, and a mise shim refuses that name. See [brew-research.md](../research/brew-research.md) for the per-ecosystem reasoning; mise owns the languages and the version-pinned-binary niche, which is where it fits best.

The image build pins each `pnpm add -g` package with an `ARG` in `Dockerfile.node`, and the ACP adapters in `Dockerfile.extras`. Without the pins, one rebuild on 2026-12-17 made the cloud template 0.31 GiB larger, above the limit of the cloud. To bump a package, run `pnpm view <package> version` and edit its `ARG`.
